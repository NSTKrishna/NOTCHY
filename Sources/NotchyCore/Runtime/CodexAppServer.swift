import Foundation

/// Translates Codex app-server protocol messages (JSON-RPC over stdio, as described by
/// `codex app-server generate-json-schema`) into NOTCHY events and approval requests.
/// Pure and stateful only in what the protocol needs remembered, so it is unit-tested with
/// messages in the shapes a real app-server sends.
public struct CodexAppServerMapper {
    /// Agent-message items whose text has streamed in as deltas, so their completed copy isn't added twice.
    private var streamedMessages: Set<String> = []
    /// File-change items seen so far, for describing their approval requests (which carry only the item id).
    private var fileChanges: [String: [String]] = [:]
    /// The last error reported for the running turn, used if the turn then fails.
    private var lastError: (message: String, info: String?)?

    public init() {}

    // MARK: Requests NOTCHY sends

    public static func initializeParams(version: String) -> [String: Any] {
        ["clientInfo": ["name": "notchy", "title": "Perch", "version": version]]
    }

    /// The thread's safety settings: Codex's read-only sandbox, asking (through NOTCHY) before
    /// anything beyond it. NOTCHY never widens these.
    public static let sandbox = "read-only"
    public static let approvalPolicy = "on-request"

    /// - Parameter instructions: added to Codex's own, as its developer instructions.
    public static func threadStartParams(cwd: String, model: String?, instructions: String? = nil) -> [String: Any] {
        var params: [String: Any] = ["cwd": cwd, "sandbox": sandbox, "approvalPolicy": approvalPolicy]
        if let model { params["model"] = model }
        if let instructions { params["developerInstructions"] = instructions }
        return params
    }

    public static func threadResumeParams(threadID: String, cwd: String, model: String?, instructions: String? = nil) -> [String: Any] {
        var params = threadStartParams(cwd: cwd, model: model, instructions: instructions)
        params["threadId"] = threadID
        params["excludeTurns"] = true
        return params
    }

    public static func turnStartParams(threadID: String, text: String, model: String?, effort: String?) -> [String: Any] {
        var params: [String: Any] = [
            "threadId": threadID,
            "input": [["type": "text", "text": text, "text_elements": []]],
        ]
        if let model { params["model"] = model }
        if let effort { params["effort"] = effort }
        return params
    }

    /// The JSON-RPC result answering an approval request.
    public static func approvalResult(_ decision: ApprovalDecision) -> [String: Any] {
        switch decision {
        case .allow: ["decision": "accept"]
        case .allowForSession: ["decision": "acceptForSession"]
        case .deny: ["decision": "decline"]
        }
    }

    // MARK: Notifications

    public mutating func events(method: String, params: [String: Any]) -> [AgentChatEvent] {
        switch method {
        case "item/started":
            guard let item = params["item"] as? [String: Any], let id = item["id"] as? String else { return [] }
            switch item["type"] as? String {
            case "agentMessage":
                return [.textBlockStarted]
            case "commandExecution":
                return [.stepStarted(id: id, title: "Running " + Self.quoted(Self.command(item["command"] as? String)), kind: .command)]
            case "fileChange":
                let paths = Self.paths(item["changes"])
                fileChanges[id] = paths
                let title = paths.count == 1 ? "Editing " + (paths[0] as NSString).lastPathComponent : "Editing \(max(paths.count, 1)) files"
                let edits = (item["changes"] as? [[String: Any]] ?? []).compactMap { change -> FileEdit? in
                    guard let path = change["path"] as? String, let diff = change["diff"] as? String, !diff.isEmpty else { return nil }
                    // A new file comes as its text, not as a diff.
                    let isNew = (change["kind"] as? [String: Any])?["type"] as? String == "add" || change["kind"] as? String == "add"
                    return isNew && !diff.contains("@@") ? FileEdit(path: path, old: "", new: diff) : FileEdit(path: path, diff: diff)
                }
                return [.stepStarted(id: id, title: title, kind: .edit, detail: edits.isEmpty ? nil : .edits(edits))]
            case "webSearch":
                return [.stepStarted(id: id, title: "Searching the web for " + Self.quoted(item["query"] as? String), kind: .web)]
            case "mcpToolCall", "dynamicToolCall":
                if item["server"] as? String == ApprovalBridgeHelper.serverName, item["tool"] as? String == AskUserTool.name {
                    return [.stepStarted(id: id, title: "Asking you a question", kind: .other)]
                }
                let name = [item["server"] as? String, item["tool"] as? String].compactMap { $0 }.joined(separator: " · ")
                return [.stepStarted(id: id, title: "Using " + (name.isEmpty ? "a tool" : name), kind: .other)]
            default:
                return []
            }

        case "item/agentMessage/delta":
            guard let delta = params["delta"] as? String else { return [] }
            if let id = params["itemId"] as? String { streamedMessages.insert(id) }
            return [.textDelta(delta)]

        case "item/completed":
            guard let item = params["item"] as? [String: Any], let id = item["id"] as? String else { return [] }
            switch item["type"] as? String {
            case "agentMessage":
                guard !streamedMessages.contains(id), let text = item["text"] as? String, !text.isEmpty else { return [] }
                return [.textDelta(text)]
            case "commandExecution":
                let exit = item["exitCode"] as? Int
                let status = item["status"] as? String
                return [.stepFinished(id: id, failed: (exit.map { $0 != 0 } ?? false) || status == "failed" || status == "declined")]
            case "fileChange":
                let status = item["status"] as? String
                return [.stepFinished(id: id, failed: status == "failed" || status == "declined")]
            case "webSearch", "mcpToolCall", "dynamicToolCall":
                return [.stepFinished(id: id, failed: item["error"] != nil && !(item["error"] is NSNull))]
            default:
                return []
            }

        case "error":
            let error = params["error"] as? [String: Any]
            if params["willRetry"] as? Bool != true, let message = error?["message"] as? String {
                lastError = (message, Self.errorInfo(error?["codexErrorInfo"]))
            }
            return []

        case "turn/completed":
            guard let turn = params["turn"] as? [String: Any] else { return [] }
            defer { lastError = nil }
            switch turn["status"] as? String {
            case "completed":
                return [.finished(result: nil)]
            case "interrupted":
                return [.cancelled]
            default:
                let error = turn["error"] as? [String: Any]
                let message = error?["message"] as? String ?? lastError?.message ?? "Codex stopped with an error."
                let info = Self.errorInfo(error?["codexErrorInfo"]) ?? lastError?.info
                return [Self.failureEvent(AgentFailure.classify(message, codexErrorInfo: info))]
            }

        default:
            return []
        }
    }

    // MARK: Approval requests

    /// The approval request for a server request, or `nil` if it isn't one NOTCHY answers.
    public func approvalRequest(method: String, requestID: String, params: [String: Any],
                                sessionKey: String, now: Date) -> ApprovalRequest? {
        let decisions = (params["availableDecisions"] as? [Any])?.compactMap { $0 as? String }
        let allowsSession = decisions.map { $0.contains("acceptForSession") } ?? true
        let reason = params["reason"] as? String
        switch method {
        case "item/commandExecution/requestApproval":
            let command = Self.command(params["command"] as? String)
            return ApprovalRequest(sessionKey: sessionKey, providerRequestID: requestID, provider: .codex, kind: .command,
                                   title: "Run " + Self.quoted(command), detail: command.isEmpty ? nil : command,
                                   reason: reason, allowsSessionApproval: allowsSession, createdAt: now)
        case "item/fileChange/requestApproval":
            let paths = (params["itemId"] as? String).flatMap { fileChanges[$0] } ?? []
            let title = paths.count == 1 ? "Edit " + (paths[0] as NSString).lastPathComponent
                : paths.isEmpty ? "Change files" : "Edit \(paths.count) files"
            let detail = paths.isEmpty ? (params["grantRoot"] as? String).map { "Write access to \($0)" } : paths.joined(separator: "\n")
            return ApprovalRequest(sessionKey: sessionKey, providerRequestID: requestID, provider: .codex, kind: .fileChange,
                                   title: title, detail: detail, reason: reason,
                                   allowsSessionApproval: allowsSession, createdAt: now)
        default:
            return nil
        }
    }

    // MARK: Helpers

    static func failureEvent(_ failure: AgentFailure) -> AgentChatEvent {
        if case let .usageLimit(message) = failure { return .usageLimitReached(message: message) }
        return .failed(message: failure.message)
    }

    private static func errorInfo(_ value: Any?) -> String? {
        if let text = value as? String { return text }
        // Object forms, e.g. {"httpConnectionFailed": {...}}: the key names the error.
        if let object = value as? [String: Any] { return object.keys.first }
        return nil
    }

    private static func paths(_ value: Any?) -> [String] {
        (value as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
    }

    /// Codex wraps commands as `/bin/zsh -lc '…'`; show the command itself.
    static func command(_ raw: String?) -> String {
        guard var text = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return "" }
        if let range = text.range(of: #"^/bin/(ba|z)?sh -l?c "#, options: .regularExpression) {
            text = String(text[range.upperBound...])
            if text.count >= 2, let first = text.first, first == text.last, first == "'" || first == "\"" {
                text = String(text.dropFirst().dropLast())
            }
        }
        return text
    }

    static func quoted(_ text: String?) -> String {
        guard let text = text?.replacingOccurrences(of: "\n", with: " "), !text.isEmpty else { return "…" }
        return "“" + (text.count > 60 ? text.prefix(59) + "…" : text) + "”"
    }
}
