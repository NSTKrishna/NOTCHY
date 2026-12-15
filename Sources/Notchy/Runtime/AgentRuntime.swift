import AppKit
import Observation
import NotchyCore

/// Every approval request from every session, and the one place they are answered.
///
/// Requests come from the providers' own mechanisms: Codex app-server requests through its
/// session; Claude Code requests through `ApprovalBroker` from NOTCHY's permission-prompt helper.
/// Whatever happens, each request gets exactly one answer: the user's, or a denial when it times
/// out, its session ends, or NOTCHY quits.
@MainActor
@Observable
final class ApprovalCenter {
    private(set) var queue = ApprovalQueue(timeout: 300)
    var pending: [ApprovalRequest] { queue.pending }

    /// Pushes an event into the conversation that owns a session.
    @ObservationIgnored var deliver: ((_ sessionKey: String, AgentChatEvent) -> Void)?
    /// A new request arrived (for the notch's alert).
    @ObservationIgnored var onNewRequest: ((ApprovalRequest) -> Void)?

    @ObservationIgnored private var responders: [String: (ApprovalDecision) -> Void] = [:]
    @ObservationIgnored private var sessionKeysByToken: [String: String] = [:]
    @ObservationIgnored private var expiryTask: Task<Void, Never>?
    @ObservationIgnored private var broker: ApprovalBroker?
    @ObservationIgnored private let helperExecutable: String?
    /// Owner-only folder for the per-session MCP config files (they hold the session tokens).
    @ObservationIgnored private let configFolder = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("notchy-\(getpid())", isDirectory: true)

    init() {
        helperExecutable = Bundle.main.executablePath ?? CommandLine.arguments.first
        let broker = ApprovalBroker(socketPath: ApprovalBroker.defaultSocketPath())
        broker.onRequest = { [weak self] request, reply in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.claudeRequested(request, reply: reply) } }
        }
        broker.onWithdraw = { [weak self] token, requestID in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.withdraw(token: token, requestID: requestID) } }
        }
        broker.onDisconnect = { [weak self] token in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.helperDisconnected(token: token) } }
        }
        do {
            try broker.start()
            self.broker = broker
        } catch {
            // Without the broker Claude Code simply keeps its default behaviour (deny what needs approval).
            self.broker = nil
        }
    }

    func stop() {
        for request in queue.pending { decide(request, .deny(reason: "NOTCHY quit before you decided.")) }
        broker?.stop()
        try? FileManager.default.removeItem(at: configFolder)
    }

    /// Forgets a session's token and config file once the session is closed.
    func closeSession(_ sessionKey: String) {
        endSession(sessionKey)
        for (token, key) in sessionKeysByToken where key == sessionKey { sessionKeysByToken[token] = nil }
        try? FileManager.default.removeItem(at: configFolder.appendingPathComponent("\(sessionKey).json"))
    }

    // MARK: Sessions

    /// The route Claude Code uses to reach NOTCHY for this session, or `nil` if approvals can't be
    /// offered (then Claude keeps denying anything that needs approval, as it does by default).
    func claudeRoute(sessionKey: String) -> ClaudeApprovalRoute? {
        guard let broker, let helperExecutable else { return nil }
        let token = sessionKeysByToken.first { $0.value == sessionKey }?.key ?? Self.randomToken()
        sessionKeysByToken[token] = sessionKey
        guard let configFile = try? ApprovalBridgeHelper.writeMCPConfig(
            helperExecutable: helperExecutable, socketPath: broker.socketPath, token: token,
            folder: configFolder, name: sessionKey) else { return nil }
        return ClaudeApprovalRoute(
            mcpConfig: configFile.path,
            toolName: ApprovalBridgeHelper.qualifiedToolName,
            respond: { _, _ in } // Claude's answers go back through the broker reply, below.
        )
    }

    /// Adds a request raised by a session (Codex). Returns `false` for a duplicate.
    @discardableResult
    func add(_ request: ApprovalRequest, responder: @escaping (ApprovalDecision) -> Void) -> Bool {
        guard queue.add(request) else { return false }
        responders[request.id] = responder
        scheduleExpiry()
        if autoApprove() {
            // Allowed as it arrives, once the session has heard about it.
            Task { @MainActor [weak self] in self?.decide(request, .allow) }
        } else {
            onNewRequest?(request)
        }
        return true
    }

    /// Whether requests are allowed without asking (the user's Auto-approve setting).
    @ObservationIgnored var autoApprove: () -> Bool = { false }

    /// Auto-approve was just turned on: allow what's already waiting, too.
    func allowAllPending() {
        for request in queue.pending { decide(request, .allow) }
    }

    /// The user's answer, or one made on their behalf. Delivered once; later answers are ignored.
    func decide(_ request: ApprovalRequest, _ decision: ApprovalDecision) {
        guard queue.resolve(request.id) != nil else { return }
        responders.removeValue(forKey: request.id)?(decision)
        deliver?(request.sessionKey, .approvalResolved(id: request.id, approved: decision.isApproval))
        scheduleExpiry()
    }

    /// A session ended (finished, failed, cancelled, closed): deny whatever it still had open.
    func endSession(_ sessionKey: String) {
        for request in queue.pending(for: sessionKey) {
            decide(request, .deny(reason: "The session ended before you decided."))
        }
    }

    func pending(for sessionKey: String) -> [ApprovalRequest] { queue.pending(for: sessionKey) }

    fileprivate func removeWithoutAnswer(_ request: ApprovalRequest) {
        _ = queue.resolve(request.id)
        responders[request.id] = nil
        scheduleExpiry()
    }

    // MARK: Claude Code (through the broker)

    private func claudeRequested(_ request: BridgeRequest, reply: @escaping @Sendable (BridgeDecision) -> Void) {
        guard let sessionKey = sessionKeysByToken[request.token] else {
            reply(.deny("This request doesn't belong to a NOTCHY session."))
            return
        }
        let approval = ClaudeApprovals.describe(toolName: request.toolName, inputJSON: request.inputJSON,
                                                sessionKey: sessionKey, requestID: request.requestID, now: .now)
        let added = add(approval) { decision in
            switch decision {
            case .allow, .allowForSession: reply(.allow)
            case let .deny(reason): reply(.deny(reason))
            }
        }
        if added { deliver?(sessionKey, .approvalRequested(approval)) }
    }

    private func withdraw(token: String, requestID: String) {
        guard let sessionKey = sessionKeysByToken[token],
              let request = queue.pending(for: sessionKey).first(where: { $0.providerRequestID == requestID }) else { return }
        _ = queue.resolve(request.id)
        responders[request.id] = nil
        deliver?(sessionKey, .approvalResolved(id: request.id, approved: false))
    }

    private func helperDisconnected(token: String) {
        guard let sessionKey = sessionKeysByToken[token] else { return }
        // Claude stopped waiting (it exited or gave up); its open requests can't be answered any more.
        for request in queue.pending(for: sessionKey) where request.provider == .claudeCode {
            _ = queue.resolve(request.id)
            responders[request.id] = nil
            deliver?(sessionKey, .approvalResolved(id: request.id, approved: false))
        }
    }

    // MARK: Timeouts

    private func scheduleExpiry() {
        expiryTask?.cancel()
        guard let next = queue.nextExpiry else { return }
        expiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(next.timeIntervalSinceNow, 0.1)))
            guard !Task.isCancelled, let self else { return }
            var copy = self.queue
            let expired = copy.expire(now: .now)
            for request in expired {
                self.decide(request, .deny(reason: "No decision in NOTCHY within 5 minutes."))
            }
            self.scheduleExpiry()
        }
    }

    private static func randomToken() -> String {
        (0..<4).map { _ in String(UInt64.random(in: .min ... .max), radix: 16) }.joined()
    }
}

/// Live agent sessions, one per conversation that has talked to an agent, any number at once.
/// It starts and continues sessions through the provider adapters, routes their events back to
/// their conversations, and wires their approval requests into `ApprovalCenter`.
@MainActor
@Observable
final class SessionManager {
    private struct Live {
        let key: String
        let agentID: String
        let session: AgentProviderSession
    }

    /// Conversations with a turn running right now.
    private(set) var running: Set<UUID> = []
    let approvals: ApprovalCenter

    @ObservationIgnored private var live: [UUID: Live] = [:]
    @ObservationIgnored private var handlers: [UUID: (AgentChatEvent) -> Void] = [:]

    init(approvals: ApprovalCenter) {
        self.approvals = approvals
        approvals.deliver = { [weak self] sessionKey, event in
            guard let self, let conversation = self.conversation(forKey: sessionKey) else { return }
            self.handlers[conversation]?(event)
        }
    }

    /// Starts a turn in a conversation, creating its session the first time.
    func send(_ prompt: String, conversation: UUID, agent: DetectedAgent, capabilities: ProviderCapabilities,
              command: CommandInstall, workingDirectory: String, resumeID: String?, searchPath: [String],
              options: TurnOptions, onEvent: @escaping (AgentChatEvent) -> Void) throws {
        guard let backend = AgentChatBackend(agentID: agent.id) else { throw AgentRuntimeError.missingCommand(agent.definition.name) }
        let entry: Live
        if let existing = live[conversation], existing.agentID == agent.id,
           existing.session.capabilities == capabilities || running.contains(conversation) {
            entry = existing
        } else {
            // A new conversation, another agent, or the CLI turned out to support more (or less)
            // than when the session started: start a fresh session that continues the same conversation.
            let previous = live[conversation]
            let resumeID = previous?.session.agentSessionID ?? resumeID
            previous?.session.close()
            let key = conversation.uuidString
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = searchPath.joined(separator: ":")
            environment["NO_COLOR"] = "1"
            let launch = SessionLaunch(sessionKey: key, executable: command.path, workingDirectory: workingDirectory,
                                       environment: environment, resumeID: resumeID)
            _ = previous
            let session = AgentProviders.makeSession(backend, capabilities: capabilities, launch: launch,
                                                     claudeApprovals: approvals.claudeRoute(sessionKey: key))
            entry = Live(key: key, agentID: agent.id, session: session)
            live[conversation] = entry
            session.onEvent = { [weak self] event in self?.route(event, conversation: conversation) }
        }
        handlers[conversation] = onEvent
        running.insert(conversation)
        do {
            try entry.session.send(prompt, options: options)
        } catch {
            running.remove(conversation)
            throw error
        }
    }

    func cancel(_ conversation: UUID) {
        live[conversation]?.session.cancel()
    }

    /// Ends a conversation's session and whatever it holds open.
    func close(_ conversation: UUID) {
        guard let entry = live.removeValue(forKey: conversation) else { return }
        approvals.closeSession(entry.key)
        entry.session.close()
        running.remove(conversation)
    }

    func closeAll() {
        for conversation in Array(live.keys) { close(conversation) }
        ProcessRegistry.shared.terminateAll()
    }

    func isRunning(_ conversation: UUID) -> Bool { running.contains(conversation) }

    func approvalSupported(for conversation: UUID) -> Bool {
        live[conversation]?.session.capabilities.approvals ?? false
    }

    // MARK: Events

    private func route(_ event: AgentChatEvent, conversation: UUID) {
        guard let entry = live[conversation] else { return }
        switch event {
        case let .approvalRequested(request):
            // Codex raises approvals through its session; register them, and drop duplicates.
            let session = entry.session
            let added = approvals.add(request) { decision in session.respond(to: request, with: decision) }
            guard added else { return }
        case let .approvalResolved(id, _):
            // The agent withdrew a request itself (Codex `serverRequest/resolved`).
            approvals.forget(id)
        case .finished, .failed, .usageLimitReached, .cancelled:
            running.remove(conversation)
            approvals.endSession(entry.key)
        default:
            break
        }
        handlers[conversation]?(event)
    }

    private func conversation(forKey key: String) -> UUID? {
        live.first { $0.value.key == key }?.key
    }
}

extension ApprovalCenter {
    /// Forgets a request the agent itself withdrew, without sending an answer.
    func forget(_ id: String) {
        guard let request = queue.pending.first(where: { $0.id == id }) else { return }
        removeWithoutAnswer(request)
    }
}
