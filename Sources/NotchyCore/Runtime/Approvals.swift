import Foundation

/// An agent asking permission to do something: run a command, change files, use a tool.
/// It comes from the provider's own approval mechanism (Claude Code's permission prompt tool,
/// Codex app-server approval requests); NOTCHY only relays the user's answer.
public struct ApprovalRequest: Identifiable, Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case command, fileChange, tool
    }

    /// Unique within NOTCHY: the session plus the provider's own request id.
    public let id: String
    /// The NOTCHY session the request belongs to.
    public let sessionKey: String
    /// The provider's id for the request (Codex JSON-RPC id, Claude `tool_use_id`).
    public let providerRequestID: String
    public let provider: AgentChatBackend
    public let kind: Kind
    /// Short and human: "Run swift test", "Edit Package.swift", "Use WebFetch".
    public let title: String
    /// The full command, the file path, or the tool input, for the user to check.
    public let detail: String?
    /// Why the agent says it needs this, when it says.
    public let reason: String?
    /// The provider can remember the approval for the rest of the session (Codex `acceptForSession`).
    public let allowsSessionApproval: Bool
    public let createdAt: Date

    public init(sessionKey: String, providerRequestID: String, provider: AgentChatBackend, kind: Kind,
                title: String, detail: String?, reason: String?, allowsSessionApproval: Bool, createdAt: Date) {
        self.id = sessionKey + "#" + providerRequestID
        self.sessionKey = sessionKey
        self.providerRequestID = providerRequestID
        self.provider = provider
        self.kind = kind
        self.title = title
        self.detail = detail
        self.reason = reason
        self.allowsSessionApproval = allowsSessionApproval
        self.createdAt = createdAt
    }
}

/// The user's answer.
public enum ApprovalDecision: Hashable, Sendable {
    case allow
    /// Allow this and similar requests for the rest of the session, where the provider supports it.
    case allowForSession
    case deny(reason: String)

    public var isApproval: Bool {
        if case .deny = self { return false }
        return true
    }
}

/// Pending approvals across every session, with the rules that keep them safe:
/// duplicates are ignored, unanswered requests expire as denials, and a session that goes away
/// takes its requests with it. Pure, so the rules are unit-tested; the app wraps it with timers.
public struct ApprovalQueue: Sendable {
    /// How long a request may wait before it is denied on the user's behalf.
    public let timeout: TimeInterval
    public private(set) var pending: [ApprovalRequest] = []

    public init(timeout: TimeInterval = 300) {
        self.timeout = timeout
    }

    /// Adds a request. Returns `false` (and changes nothing) for a duplicate of one already pending.
    @discardableResult
    public mutating func add(_ request: ApprovalRequest) -> Bool {
        guard !pending.contains(where: { $0.id == request.id }) else { return false }
        pending.append(request)
        return true
    }

    /// Removes and returns the request, if it is still pending. A second answer to the same
    /// request finds nothing, so a decision is only ever delivered once.
    public mutating func resolve(_ id: String) -> ApprovalRequest? {
        guard let index = pending.firstIndex(where: { $0.id == id }) else { return nil }
        return pending.remove(at: index)
    }

    /// Removes and returns every request that has waited longer than `timeout`.
    public mutating func expire(now: Date) -> [ApprovalRequest] {
        let expired = pending.filter { now.timeIntervalSince($0.createdAt) >= timeout }
        pending.removeAll { now.timeIntervalSince($0.createdAt) >= timeout }
        return expired
    }

    /// Removes and returns a session's requests (it ended, crashed or was cancelled).
    public mutating func drop(sessionKey: String) -> [ApprovalRequest] {
        let dropped = pending.filter { $0.sessionKey == sessionKey }
        pending.removeAll { $0.sessionKey == sessionKey }
        return dropped
    }

    public func pending(for sessionKey: String) -> [ApprovalRequest] {
        pending.filter { $0.sessionKey == sessionKey }
    }

    /// When the oldest request will expire, for scheduling the next check.
    public var nextExpiry: Date? {
        pending.map(\.createdAt).min().map { $0.addingTimeInterval(timeout) }
    }
}

/// Describes Claude Code permission requests (tool name plus input, as its permission prompt
/// tool receives them) for the approval card.
public enum ClaudeApprovals {
    public static func describe(toolName: String, inputJSON: String, sessionKey: String,
                                requestID: String, now: Date) -> ApprovalRequest {
        let input = (try? JSONSerialization.jsonObject(with: Data(inputJSON.utf8)) as? [String: Any]) ?? [:]
        let text = { (key: String) in (input[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
        let file = { (key: String) in text(key).map { ($0 as NSString).lastPathComponent } ?? "a file" }
        let lines = { (value: String?) in value.map { $0.isEmpty ? 0 : $0.split(separator: "\n", omittingEmptySubsequences: false).count } ?? 0 }
        let lineCount = { (count: Int) in "\(count) line\(count == 1 ? "" : "s")" }

        let kind: ApprovalRequest.Kind
        let title: String
        var detail: String?
        switch toolName {
        case "Bash":
            kind = .command
            title = "Run " + quoted(text("command"))
            detail = text("command")
        case "Edit":
            kind = .fileChange
            title = "Edit " + file("file_path")
            detail = [text("file_path"), "−\(lines(text("old_string"))) +\(lines(text("new_string"))) lines"].compactMap { $0 }.joined(separator: "\n")
        case "MultiEdit":
            kind = .fileChange
            title = "Edit " + file("file_path")
            let count = (input["edits"] as? [Any])?.count ?? 0
            detail = [text("file_path"), "\(count) edit\(count == 1 ? "" : "s")"].compactMap { $0 }.joined(separator: "\n")
        case "Write":
            kind = .fileChange
            title = "Write " + file("file_path")
            detail = [text("file_path"), lineCount(lines(input["content"] as? String))].compactMap { $0 }.joined(separator: "\n")
        case "NotebookEdit":
            kind = .fileChange
            title = "Edit " + file("notebook_path")
            detail = text("notebook_path")
        case "WebFetch":
            kind = .tool
            title = "Fetch " + (text("url").flatMap { URL(string: $0)?.host } ?? "a web page")
            detail = text("url")
        case "WebSearch":
            kind = .tool
            title = "Search the web for " + quoted(text("query"))
        default:
            kind = .tool
            let parts = toolName.split(separator: "_", omittingEmptySubsequences: true)
            title = toolName.hasPrefix("mcp__") && parts.count >= 3
                ? "Use \(parts[1]) · \(parts.dropFirst(2).joined(separator: "_"))"
                : "Use \(toolName)"
            detail = compact(input)
        }
        return ApprovalRequest(sessionKey: sessionKey, providerRequestID: requestID, provider: .claudeCode, kind: kind,
                               title: title, detail: detail, reason: text("description"),
                               allowsSessionApproval: false, createdAt: now)
    }

    private static func quoted(_ text: String?) -> String {
        guard let text = text?.replacingOccurrences(of: "\n", with: " "), !text.isEmpty else { return "…" }
        return "“" + (text.count > 60 ? text.prefix(59) + "…" : text) + "”"
    }

    private static func compact(_ input: [String: Any]) -> String? {
        guard !input.isEmpty, let data = try? JSONSerialization.data(withJSONObject: input, options: [.sortedKeys]) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        return text.count > 400 ? String(text.prefix(399)) + "…" : text
    }
}
