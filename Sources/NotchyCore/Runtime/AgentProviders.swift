import Foundation

/// What a session needs to start an agent CLI.
public struct SessionLaunch: Sendable {
    /// NOTCHY's id for the session; approval requests carry it.
    public let sessionKey: String
    public let executable: String
    public let workingDirectory: String
    public let environment: [String: String]
    /// The agent's own conversation id, to continue an earlier conversation.
    public let resumeID: String?

    public init(sessionKey: String, executable: String, workingDirectory: String,
                environment: [String: String], resumeID: String?) {
        self.sessionKey = sessionKey
        self.executable = executable
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.resumeID = resumeID
    }
}

public struct TurnOptions: Sendable, Equatable {
    public var model: String?
    public var effort: String?

    public init(model: String? = nil, effort: String? = nil) {
        self.model = model
        self.effort = effort
    }
}

/// How Claude Code reaches NOTCHY for approvals: an MCP server (NOTCHY's own helper) that its
/// `--permission-prompt-tool` calls.
public struct ClaudeApprovalRoute: Sendable {
    /// The `--mcp-config` value naming the helper: a path to an owner-only JSON file (or JSON text).
    public let mcpConfig: String
    /// The `mcp__<server>__<tool>` name for `--permission-prompt-tool`.
    public let toolName: String
    /// Delivers the user's decision back to the waiting helper.
    public let respond: @Sendable (ApprovalRequest, ApprovalDecision) -> Void

    public init(mcpConfig: String, toolName: String, respond: @escaping @Sendable (ApprovalRequest, ApprovalDecision) -> Void) {
        self.mcpConfig = mcpConfig
        self.toolName = toolName
        self.respond = respond
    }
}

/// One conversation with one agent, however that agent's CLI works underneath. Everything a
/// session reports arrives through `onEvent`, on the main actor.
@MainActor
public protocol AgentProviderSession: AnyObject {
    var provider: AgentChatBackend { get }
    var capabilities: ProviderCapabilities { get }
    /// The agent's own conversation id, once known.
    var agentSessionID: String? { get }
    var onEvent: ((AgentChatEvent) -> Void)? { get set }
    /// Starts a turn: the first prompt, or a follow-up in the same conversation.
    func send(_ prompt: String, options: TurnOptions) throws
    /// Cancels the running turn. The session reports `.cancelled` when it has stopped.
    func cancel()
    /// Answers an approval request this session raised.
    func respond(to request: ApprovalRequest, with decision: ApprovalDecision)
    /// Ends the session and any process it holds.
    func close()
}

public enum AgentProviders {
    /// The right adapter for the provider and what its installed CLI supports.
    @MainActor
    public static func makeSession(_ provider: AgentChatBackend, capabilities: ProviderCapabilities,
                                   launch: SessionLaunch, claudeApprovals: ClaudeApprovalRoute?) -> AgentProviderSession {
        switch provider {
        case .claudeCode:
            return ClaudeProviderSession(launch: launch, capabilities: capabilities,
                                         approvals: capabilities.approvals ? claudeApprovals : nil)
        case .codex:
            if capabilities.appServer {
                return CodexAppServerSession(launch: launch, capabilities: capabilities)
            }
            return CodexExecSession(launch: launch, capabilities: capabilities)
        }
    }
}

// MARK: - Claude Code

/// Claude Code: one `claude -p` process per turn, continued with `--resume`. Approvals go
/// through `--permission-prompt-tool` to NOTCHY's helper; Claude's permission mode stays its
/// default, so its own rules (deny lists included) decide first.
@MainActor
public final class ClaudeProviderSession: AgentProviderSession {
    public let provider = AgentChatBackend.claudeCode
    public let capabilities: ProviderCapabilities
    public private(set) var agentSessionID: String?
    public var onEvent: ((AgentChatEvent) -> Void)?

    private let launch: SessionLaunch
    private let approvals: ClaudeApprovalRoute?
    private var process: ManagedProcess?
    private var turnEnded = true

    public init(launch: SessionLaunch, capabilities: ProviderCapabilities, approvals: ClaudeApprovalRoute?) {
        self.launch = launch
        self.capabilities = capabilities
        self.approvals = approvals
        agentSessionID = launch.resumeID
    }

    /// The command line for one turn.
    public func arguments(options: TurnOptions) -> [String] {
        var arguments = AgentChatBackend.claudeCode.arguments(
            sessionID: agentSessionID, workingDirectory: launch.workingDirectory,
            model: capabilities.modelSelection ? options.model : nil,
            effort: capabilities.effortSelection ? options.effort : nil)
        if let approvals {
            arguments += ["--mcp-config", approvals.mcpConfig, "--permission-prompt-tool", approvals.toolName]
        }
        return arguments
    }

    public func send(_ prompt: String, options: TurnOptions) throws {
        guard process == nil else { throw AgentRuntimeError.turnInProgress }
        let parser = ParserBox(AgentChatBackend.claudeCode.makeParser())
        let process = ManagedProcess(executable: launch.executable, arguments: arguments(options: options),
                                     workingDirectory: launch.workingDirectory, environment: launch.environment)
        turnEnded = false
        try process.start(
            onLine: { [weak self] line in
                MainActor.assumeIsolated {
                    for event in parser.parse(line) { self?.emit(event) }
                }
            },
            onExit: { [weak self] exit in
                MainActor.assumeIsolated { self?.exited(exit) }
            })
        self.process = process
        process.write(prompt)
        process.closeInput()
    }

    public func cancel() { process?.terminate() }

    public func respond(to request: ApprovalRequest, with decision: ApprovalDecision) {
        approvals?.respond(request, decision)
    }

    public func close() {
        process?.terminate()
        process = nil
    }

    private func emit(_ event: AgentChatEvent) {
        switch event {
        case let .sessionStarted(id, _):
            agentSessionID = id
        case let .failed(message):
            turnEnded = true
            onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(message)))
            return
        case .finished:
            turnEnded = true
        default:
            break
        }
        onEvent?(event)
    }

    private func exited(_ exit: ManagedProcess.Exit) {
        process = nil
        guard !turnEnded else { return }
        turnEnded = true
        if exit.wasTerminated {
            onEvent?(.cancelled)
        } else if exit.status == 0 {
            onEvent?(.finished(result: nil))
        } else {
            onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(
                Self.lastLine(exit.errorOutput) ?? "Claude Code exited with status \(exit.status).")))
        }
    }

    static func lastLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty }
    }
}

// MARK: - Codex app-server

/// Codex through `codex app-server`: one long-lived process per conversation, JSON-RPC over
/// stdio. Approval requests arrive as server requests and are answered with the user's decision.
/// The thread runs in Codex's read-only sandbox with `on-request` approvals.
@MainActor
public final class CodexAppServerSession: AgentProviderSession {
    public let provider = AgentChatBackend.codex
    public let capabilities: ProviderCapabilities
    public private(set) var agentSessionID: String?
    public var onEvent: ((AgentChatEvent) -> Void)?

    private let launch: SessionLaunch
    private var process: ManagedProcess?
    private var mapper = CodexAppServerMapper()
    private var nextID = 0
    private var pendingResponses: [Int: ([String: Any]?, String?) -> Void] = [:]
    /// Approval requests awaiting the user, by their JSON-RPC id.
    private var openApprovals: [String: Any] = [:]
    private var ready = false
    private var queued: (String, TurnOptions)?
    private var activeTurnID: String?
    private var turnRunning = false

    public init(launch: SessionLaunch, capabilities: ProviderCapabilities) {
        self.launch = launch
        self.capabilities = capabilities
        agentSessionID = launch.resumeID
    }

    public func send(_ prompt: String, options: TurnOptions) throws {
        guard !turnRunning else { throw AgentRuntimeError.turnInProgress }
        turnRunning = true
        if process == nil { try startServer(model: options.model) }
        if ready { startTurn(prompt, options: options) } else { queued = (prompt, options) }
    }

    public func cancel() {
        guard turnRunning else { return }
        guard let threadID = agentSessionID, let turnID = activeTurnID else {
            // Not started yet: there is nothing to interrupt, so end the process.
            process?.terminate()
            return
        }
        request("turn/interrupt", ["threadId": threadID, "turnId": turnID]) { [weak self] _, error in
            if error != nil { self?.process?.terminate() }
        }
        // If the server doesn't confirm, don't leave the user waiting.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.turnRunning == true { self?.process?.terminate() }
        }
    }

    public func respond(to request: ApprovalRequest, with decision: ApprovalDecision) {
        guard let id = openApprovals.removeValue(forKey: request.providerRequestID) else { return }
        writeMessage(["id": id, "result": CodexAppServerMapper.approvalResult(decision)])
    }

    public func close() {
        process?.terminate()
        process = nil
    }

    // MARK: Protocol

    private func startServer(model: String?) throws {
        let process = ManagedProcess(executable: launch.executable, arguments: ["app-server"],
                                     workingDirectory: launch.workingDirectory, environment: launch.environment)
        try process.start(
            onLine: { [weak self] line in MainActor.assumeIsolated { self?.received(line) } },
            onExit: { [weak self] exit in MainActor.assumeIsolated { self?.exited(exit) } })
        self.process = process

        request("initialize", CodexAppServerMapper.initializeParams(version: "0.1")) { [weak self] _, error in
            guard let self else { return }
            if let error { return self.failTurn(error) }
            self.writeMessage(["method": "initialized", "params": [String: Any]()])
            let cwd = self.launch.workingDirectory
            let (method, params) = self.agentSessionID.map {
                ("thread/resume", CodexAppServerMapper.threadResumeParams(threadID: $0, cwd: cwd, model: model))
            } ?? ("thread/start", CodexAppServerMapper.threadStartParams(cwd: cwd, model: model))
            self.request(method, params) { result, error in
                if let error { return self.failTurn(error) }
                guard let thread = result?["thread"] as? [String: Any], let id = thread["id"] as? String else {
                    return self.failTurn("Codex didn't return a conversation.")
                }
                self.agentSessionID = id
                self.onEvent?(.sessionStarted(id: id, model: result?["model"] as? String))
                self.ready = true
                if let (prompt, options) = self.queued {
                    self.queued = nil
                    self.startTurn(prompt, options: options)
                }
            }
        }
    }

    private func startTurn(_ prompt: String, options: TurnOptions) {
        guard let threadID = agentSessionID else { return failTurn("Codex conversation isn't ready.") }
        let params = CodexAppServerMapper.turnStartParams(
            threadID: threadID, text: prompt,
            model: capabilities.modelSelection ? options.model : nil,
            effort: capabilities.effortSelection ? options.effort : nil)
        request("turn/start", params) { [weak self] result, error in
            if let error { return self?.failTurn(error) ?? () }
            self?.activeTurnID = (result?["turn"] as? [String: Any])?["id"] as? String
        }
    }

    private func received(_ line: String) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let method = message["method"] as? String
        let params = message["params"] as? [String: Any] ?? [:]

        if method == nil, let id = message["id"] as? Int {
            // A response to one of NOTCHY's requests.
            let error = (message["error"] as? [String: Any])?["message"] as? String
            pendingResponses.removeValue(forKey: id)?(message["result"] as? [String: Any], error)
            return
        }
        guard let method else { return }

        if let id = message["id"] {
            // A request from the server: an approval, or something NOTCHY doesn't support.
            let key = "\(id)"
            if let approval = mapper.approvalRequest(method: method, requestID: key, params: params,
                                                     sessionKey: launch.sessionKey, now: .now) {
                openApprovals[key] = id
                onEvent?(.approvalRequested(approval))
            } else {
                // Decline anything else (questions, permission profiles, elicitations) explicitly,
                // rather than leaving Codex waiting.
                writeMessage(["id": id, "error": ["code": -32601, "message": "Not supported by NOTCHY"]])
            }
            return
        }

        if method == "turn/started" {
            activeTurnID = (params["turn"] as? [String: Any])?["id"] as? String
        }
        if method == "serverRequest/resolved", let requestID = params["requestId"] {
            // Codex withdrew a request (for example, the turn was interrupted).
            let key = "\(requestID)"
            if openApprovals.removeValue(forKey: key) != nil {
                onEvent?(.approvalResolved(id: launch.sessionKey + "#" + key, approved: false))
            }
        }
        for event in mapper.events(method: method, params: params) {
            if case .finished = event { turnFinished() }
            if case .failed = event { turnFinished() }
            if case .usageLimitReached = event { turnFinished() }
            if case .cancelled = event { turnFinished() }
            onEvent?(event)
        }
    }

    private func turnFinished() {
        turnRunning = false
        activeTurnID = nil
        openApprovals.removeAll()
    }

    private func failTurn(_ message: String) {
        guard turnRunning else { return }
        turnFinished()
        onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(message)))
    }

    private func exited(_ exit: ManagedProcess.Exit) {
        process = nil
        ready = false
        pendingResponses.removeAll()
        guard turnRunning else { return }
        turnFinished()
        if exit.wasTerminated {
            onEvent?(.cancelled)
        } else {
            onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(
                ClaudeProviderSession.lastLine(exit.errorOutput) ?? "Codex app-server exited with status \(exit.status).")))
        }
    }

    private func request(_ method: String, _ params: [String: Any], completion: @escaping ([String: Any]?, String?) -> Void) {
        nextID += 1
        pendingResponses[nextID] = completion
        writeMessage(["id": nextID, "method": method, "params": params])
    }

    private func writeMessage(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              let line = String(data: data, encoding: .utf8) else { return }
        process?.writeLine(line)
    }
}

// MARK: - Codex exec (fallback)

/// Codex without app-server: one `codex exec --json` per turn, read-only, no approvals.
@MainActor
public final class CodexExecSession: AgentProviderSession {
    public let provider = AgentChatBackend.codex
    public let capabilities: ProviderCapabilities
    public private(set) var agentSessionID: String?
    public var onEvent: ((AgentChatEvent) -> Void)?

    private let launch: SessionLaunch
    private var process: ManagedProcess?
    private var turnEnded = true

    public init(launch: SessionLaunch, capabilities: ProviderCapabilities) {
        self.launch = launch
        self.capabilities = capabilities
        agentSessionID = launch.resumeID
    }

    public func send(_ prompt: String, options: TurnOptions) throws {
        guard process == nil else { throw AgentRuntimeError.turnInProgress }
        let parser = ParserBox(AgentChatBackend.codex.makeParser())
        let arguments = AgentChatBackend.codex.arguments(
            sessionID: agentSessionID, workingDirectory: launch.workingDirectory,
            model: options.model, effort: capabilities.effortSelection ? options.effort : nil)
        let process = ManagedProcess(executable: launch.executable, arguments: arguments,
                                     workingDirectory: launch.workingDirectory, environment: launch.environment)
        turnEnded = false
        try process.start(
            onLine: { [weak self] line in
                MainActor.assumeIsolated { for event in parser.parse(line) { self?.emit(event) } }
            },
            onExit: { [weak self] exit in MainActor.assumeIsolated { self?.exited(exit) } })
        self.process = process
        process.write(prompt)
        process.closeInput()
    }

    public func cancel() { process?.terminate() }
    public func respond(to request: ApprovalRequest, with decision: ApprovalDecision) {}
    public func close() { process?.terminate(); process = nil }

    private func emit(_ event: AgentChatEvent) {
        switch event {
        case let .sessionStarted(id, _): agentSessionID = id
        case let .failed(message):
            turnEnded = true
            onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(message)))
            return
        case .finished: turnEnded = true
        default: break
        }
        onEvent?(event)
    }

    private func exited(_ exit: ManagedProcess.Exit) {
        process = nil
        guard !turnEnded else { return }
        turnEnded = true
        if exit.wasTerminated { onEvent?(.cancelled) }
        else if exit.status == 0 { onEvent?(.finished(result: nil)) }
        else {
            onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(
                ClaudeProviderSession.lastLine(exit.errorOutput) ?? "Codex exited with status \(exit.status).")))
        }
    }
}

public enum AgentRuntimeError: Error, Equatable, LocalizedError {
    case turnInProgress
    case missingCommand(String)

    public var errorDescription: String? {
        switch self {
        case .turnInProgress: "This conversation is already working on something."
        case let .missingCommand(name): "\(name)'s command-line tool wasn't found."
        }
    }
}

/// Holds a stream parser for a process's line callbacks, which all run on the main queue.
final class ParserBox: @unchecked Sendable {
    private var parser: AgentStreamParser
    init(_ parser: AgentStreamParser) { self.parser = parser }
    func parse(_ line: String) -> [AgentChatEvent] { parser.parse(line: line) }
}
