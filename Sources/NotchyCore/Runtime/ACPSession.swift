import Foundation

/// How an agent that speaks ACP reaches Perch for questions: Perch's helper, which the agent
/// starts as an MCP server when the session is made. It goes in over standard input with the
/// rest of the session's settings, so the token is never on a command line.
public struct HelperRoute: Sendable {
    public let command: String
    public let arguments: [String]
    /// The helper's environment: the session token.
    public let environment: [String: String]

    public init(command: String, arguments: [String], environment: [String: String]) {
        self.command = command
        self.arguments = arguments
        self.environment = environment
    }
}

/// Translates the Agent Client Protocol (JSON-RPC over stdio; agentclientprotocol.com, version 1)
/// into Perch's events and approval requests. One protocol, many agents: Gemini CLI and Cursor's
/// CLI both speak it. Pure, so it is unit-tested with messages in the protocol's shapes.
public struct ACPMapper {
    /// Tool calls already shown as steps.
    private var steps: Set<String> = []
    /// A tool call came since the last text, so the next text starts a new block.
    private var textInterrupted = false

    public init() {}

    // MARK: Requests Perch sends

    /// Perch offers the agent no file or terminal access of its own: the agent uses its own tools
    /// and asks permission for them.
    public static func initializeParams(version: String) -> [String: Any] {
        ["protocolVersion": 1,
         "clientCapabilities": ["fs": ["readTextFile": false, "writeTextFile": false], "terminal": false],
         "clientInfo": ["name": "perch", "title": "Perch", "version": version]]
    }

    public static func sessionParams(cwd: String, helper: HelperRoute?, sessionID: String? = nil) -> [String: Any] {
        var servers: [[String: Any]] = []
        if let helper {
            servers.append(["name": ApprovalBridgeHelper.serverName, "command": helper.command, "args": helper.arguments,
                            "env": helper.environment.sorted { $0.key < $1.key }.map { ["name": $0.key, "value": $0.value] }])
        }
        var params: [String: Any] = ["cwd": cwd, "mcpServers": servers]
        if let sessionID { params["sessionId"] = sessionID }
        return params
    }

    /// - Parameter preface: said before the user's words, once: the protocol has no place for instructions.
    public static func promptParams(sessionID: String, text: String, preface: String? = nil) -> [String: Any] {
        let blocks = [preface, text].compactMap { $0 }.map { ["type": "text", "text": $0] }
        return ["sessionId": sessionID, "prompt": blocks]
    }

    // MARK: Updates

    /// The events for one `session/update` notification's `update`.
    public mutating func events(update: [String: Any]) -> [AgentChatEvent] {
        switch update["sessionUpdate"] as? String {
        case "agent_message_chunk":
            guard let text = (update["content"] as? [String: Any])?["text"] as? String, !text.isEmpty else { return [] }
            defer { textInterrupted = false }
            return textInterrupted ? [.textBlockStarted, .textDelta(text)] : [.textDelta(text)]

        case "tool_call", "tool_call_update":
            guard let id = update["toolCallId"] as? String else { return [] }
            var events: [AgentChatEvent] = []
            if steps.insert(id).inserted || (update["sessionUpdate"] as? String == "tool_call" && update["title"] != nil) {
                textInterrupted = true
                events.append(.stepStarted(id: id, title: Self.title(of: update), kind: Self.stepKind(update["kind"] as? String)))
            }
            switch update["status"] as? String {
            case "completed": events.append(.stepFinished(id: id, failed: false))
            case "failed": events.append(.stepFinished(id: id, failed: true))
            default: break
            }
            return events

        default:
            return [] // Thoughts, plans, the user's own words echoed back, mode changes.
        }
    }

    // MARK: Permission requests

    /// Whether a tool call is Perch's own `ask_user`, which needs no permission and reads as a question.
    public static func isQuestion(_ toolCall: [String: Any]) -> Bool {
        (toolCall["title"] as? String)?.contains(AskUserTool.name) ?? false
    }

    /// The approval request for a `session/request_permission`.
    public static func approvalRequest(params: [String: Any], requestID: String, sessionKey: String,
                                       provider: AgentChatBackend, now: Date) -> ApprovalRequest {
        let toolCall = params["toolCall"] as? [String: Any] ?? [:]
        let input = toolCall["rawInput"] as? [String: Any] ?? [:]
        let kind: ApprovalRequest.Kind = switch toolCall["kind"] as? String {
        case "execute": .command
        case "edit", "delete", "move": .fileChange
        default: .tool
        }
        let command = input["command"] as? String
        let paths = (toolCall["locations"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
        let detail = command ?? (paths.isEmpty ? nil : paths.joined(separator: "\n"))
        let kinds = (params["options"] as? [[String: Any]] ?? []).compactMap { $0["kind"] as? String }
        return ApprovalRequest(sessionKey: sessionKey, providerRequestID: requestID, provider: provider, kind: kind,
                               title: clip(title(of: toolCall), 80), detail: detail.map { clip($0, 400) },
                               reason: input["description"] as? String,
                               allowsSessionApproval: kinds.contains("allow_always"), createdAt: now)
    }

    /// The JSON-RPC result answering a permission request, chosen from the options the agent offered.
    public static func permissionResult(_ decision: ApprovalDecision, options: [[String: Any]]) -> [String: Any] {
        let wanted: [String] = switch decision {
        case .allow: ["allow_once", "allow_always"]
        case .allowForSession: ["allow_always", "allow_once"]
        case .deny: ["reject_once", "reject_always"]
        }
        for kind in wanted {
            if let id = options.first(where: { $0["kind"] as? String == kind })?["optionId"] as? String {
                return ["outcome": ["outcome": "selected", "optionId": id]]
            }
        }
        return cancelledPermission // Nothing on offer says what was decided: nothing runs.
    }

    public static var cancelledPermission: [String: Any] { ["outcome": ["outcome": "cancelled"]] }

    // MARK: Helpers

    static func title(of toolCall: [String: Any]) -> String {
        if isQuestion(toolCall) { return "Asking you a question" }
        let title = (toolCall["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? "Using a tool" : clip(title.replacingOccurrences(of: "\n", with: " "), 120)
    }

    static func stepKind(_ kind: String?) -> AgentStep.Kind {
        switch kind {
        case "read": .read
        case "edit", "delete", "move": .edit
        case "search": .search
        case "execute": .command
        case "fetch": .web
        case "think": .plan
        default: .other
        }
    }

    private static func clip(_ text: String, _ length: Int) -> String {
        text.count > length ? String(text.prefix(length - 1)) + "…" : text
    }
}

/// An agent that speaks ACP: one long-lived process per conversation. Its permission requests
/// become approvals, and, given a helper route, it can ask the user through `ask_user`.
@MainActor
public final class ACPSession: AgentProviderSession {
    public let provider: AgentChatBackend
    public let capabilities: ProviderCapabilities
    public private(set) var agentSessionID: String?
    public var onEvent: ((AgentChatEvent) -> Void)?

    private let launch: SessionLaunch
    private let arguments: [String]
    private let helper: HelperRoute?
    private var process: ManagedProcess?
    private var mapper = ACPMapper()
    private var nextID = 0
    private var pendingResponses: [Int: ([String: Any]?, String?) -> Void] = [:]
    /// Permission requests awaiting the user, by their JSON-RPC id: the id as sent, and the options on offer.
    private var openPermissions: [String: (id: Any, options: [[String: Any]])] = [:]
    private var ready = false
    /// An earlier conversation is being loaded: the agent replays it, and none of that is new.
    private var replaying = false
    private var queued: String?
    private var turnRunning = false
    /// Whether this process has been told about `ask_user` yet.
    private var instructed = false

    public init(provider: AgentChatBackend, launch: SessionLaunch, capabilities: ProviderCapabilities, helper: HelperRoute? = nil) {
        self.provider = provider
        self.launch = launch
        self.capabilities = capabilities
        self.arguments = provider.arguments(sessionID: nil, workingDirectory: launch.workingDirectory)
        self.helper = helper
        agentSessionID = launch.resumeID
    }

    public func send(_ prompt: String, options: TurnOptions) throws {
        guard !turnRunning else { throw AgentRuntimeError.turnInProgress }
        turnRunning = true
        if process == nil {
            do { try startAgent() } catch {
                turnRunning = false
                throw error
            }
        }
        if ready { startTurn(prompt) } else { queued = prompt }
    }

    public func cancel() {
        guard turnRunning else { return }
        guard ready, let sessionID = agentSessionID else {
            process?.terminate()
            return
        }
        // Whatever it was waiting to be allowed is off, as the protocol asks.
        for (_, open) in openPermissions { writeMessage(["id": open.id, "result": ACPMapper.cancelledPermission]) }
        openPermissions.removeAll()
        writeMessage(["method": "session/cancel", "params": ["sessionId": sessionID]])
        // If the agent doesn't end the turn, don't leave the user waiting.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if self?.turnRunning == true { self?.process?.terminate() }
        }
    }

    public func respond(to request: ApprovalRequest, with decision: ApprovalDecision) {
        guard let open = openPermissions.removeValue(forKey: request.providerRequestID) else { return }
        writeMessage(["id": open.id, "result": ACPMapper.permissionResult(decision, options: open.options)])
    }

    public func close() {
        process?.terminate()
        process = nil
    }

    // MARK: Protocol

    private func startAgent() throws {
        let process = ManagedProcess(executable: launch.executable, arguments: arguments,
                                     workingDirectory: launch.workingDirectory, environment: launch.environment)
        try process.start(
            onLine: { [weak self] line in MainActor.assumeIsolated { self?.received(line) } },
            onExit: { [weak self] exit in MainActor.assumeIsolated { self?.exited(exit) } })
        self.process = process
        instructed = false

        request("initialize", ACPMapper.initializeParams(version: "1")) { [weak self] result, error in
            guard let self else { return }
            if let error { return self.failTurn(error) }
            let canLoad = (result?["agentCapabilities"] as? [String: Any])?["loadSession"] as? Bool ?? false
            if let earlier = self.agentSessionID, canLoad {
                self.replaying = true
                let params = ACPMapper.sessionParams(cwd: self.launch.workingDirectory, helper: self.helper, sessionID: earlier)
                self.request("session/load", params) { _, error in
                    self.replaying = false
                    // An earlier conversation the agent no longer has: go on in a new one.
                    if error != nil { self.newSession() } else { self.sessionReady(earlier) }
                }
            } else {
                self.newSession()
            }
        }
    }

    private func newSession() {
        request("session/new", ACPMapper.sessionParams(cwd: launch.workingDirectory, helper: helper)) { [weak self] result, error in
            guard let self else { return }
            if let error { return self.failTurn(error) }
            guard let id = result?["sessionId"] as? String else { return self.failTurn("The agent didn't start a conversation.") }
            self.sessionReady(id)
        }
    }

    private func sessionReady(_ id: String) {
        agentSessionID = id
        onEvent?(.sessionStarted(id: id, model: nil))
        ready = true
        if let prompt = queued {
            queued = nil
            startTurn(prompt)
        }
    }

    private func startTurn(_ prompt: String) {
        guard let sessionID = agentSessionID else { return failTurn("The conversation isn't ready.") }
        let preface = helper != nil && !instructed
            ? AskUserTool.instructions(toolName: AskUserTool.name) + "\n\nWhat the user asked follows."
            : nil
        instructed = true
        request("session/prompt", ACPMapper.promptParams(sessionID: sessionID, text: prompt, preface: preface)) { [weak self] result, error in
            guard let self, self.turnRunning else { return }
            if let error { return self.failTurn(error) }
            self.turnFinished()
            switch result?["stopReason"] as? String {
            case "cancelled": self.onEvent?(.cancelled)
            case "refusal": self.onEvent?(.failed(message: "The agent declined to answer."))
            default: self.onEvent?(.finished(result: nil))
            }
        }
    }

    private func received(_ line: String) {
        guard let data = line.data(using: .utf8),
              let message = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let method = message["method"] as? String
        let params = message["params"] as? [String: Any] ?? [:]

        if method == nil, let id = message["id"] as? Int {
            // A response to one of Perch's requests.
            let error = (message["error"] as? [String: Any])?["message"] as? String
            pendingResponses.removeValue(forKey: id)?(message["result"] as? [String: Any], error)
            return
        }
        guard let method else { return }

        if let id = message["id"] {
            guard method == "session/request_permission" else {
                // Files and terminals of Perch's: not offered, so not asked for by an agent that listens.
                writeMessage(["id": id, "error": ["code": -32601, "message": "Not supported by Perch"]])
                return
            }
            let options = params["options"] as? [[String: Any]] ?? []
            if helper != nil, ACPMapper.isQuestion(params["toolCall"] as? [String: Any] ?? [:]) {
                // Asking the user something needs no permission of its own.
                writeMessage(["id": id, "result": ACPMapper.permissionResult(.allow, options: options)])
                return
            }
            let key = "\(id)"
            openPermissions[key] = (id, options)
            onEvent?(.approvalRequested(ACPMapper.approvalRequest(params: params, requestID: key, sessionKey: launch.sessionKey,
                                                                  provider: provider, now: .now)))
            return
        }

        if method == "session/update", !replaying, let update = params["update"] as? [String: Any] {
            for event in mapper.events(update: update) { onEvent?(event) }
        }
    }

    private func turnFinished() {
        turnRunning = false
        openPermissions.removeAll()
    }

    private func failTurn(_ message: String) {
        guard turnRunning else { return }
        turnFinished()
        queued = nil
        onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(message)))
    }

    private func exited(_ exit: ManagedProcess.Exit) {
        process = nil
        ready = false
        replaying = false
        pendingResponses.removeAll()
        guard turnRunning else { return }
        turnFinished()
        queued = nil
        if exit.wasTerminated {
            onEvent?(.cancelled)
        } else {
            onEvent?(CodexAppServerMapper.failureEvent(AgentFailure.classify(
                ClaudeProviderSession.lastLine(exit.errorOutput) ?? "The agent exited with status \(exit.status).")))
        }
    }

    private func request(_ method: String, _ params: [String: Any], completion: @escaping ([String: Any]?, String?) -> Void) {
        nextID += 1
        pendingResponses[nextID] = completion
        writeMessage(["id": nextID, "method": method, "params": params])
    }

    private func writeMessage(_ message: [String: Any]) {
        var message = message
        message["jsonrpc"] = "2.0"
        guard let data = try? JSONSerialization.data(withJSONObject: message),
              let line = String(data: data, encoding: .utf8) else { return }
        process?.writeLine(line)
    }
}
