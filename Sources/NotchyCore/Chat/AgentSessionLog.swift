import Foundation

/// A past conversation an agent saved on disk.
public struct AgentSessionSummary: Identifiable, Hashable, Sendable {
    /// The agent's own session id, which resumes it.
    public let id: String
    public let agentID: String
    public let title: String
    /// The folder the agent worked in, when the log says.
    public let workingDirectory: String?
    public let updated: Date
    public let path: String

    public init(id: String, agentID: String, title: String, workingDirectory: String?, updated: Date, path: String) {
        self.id = id
        self.agentID = agentID
        self.title = title
        self.workingDirectory = workingDirectory
        self.updated = updated
        self.path = path
    }
}

/// One project folder an agent has worked in, from its session logs.
public struct AgentFolderSummary: Identifiable, Hashable, Sendable {
    public let path: String
    public let sessionCount: Int
    public let lastUsed: Date
    public var id: String { path }
    public var name: String { (path as NSString).lastPathComponent }

    /// Folders from sessions, most recently used first.
    public static func group(_ sessions: [AgentSessionSummary]) -> [AgentFolderSummary] {
        Dictionary(grouping: sessions.filter { $0.workingDirectory != nil }, by: { $0.workingDirectory! })
            .map { path, sessions in
                AgentFolderSummary(path: path, sessionCount: sessions.count,
                                   lastUsed: sessions.map(\.updated).max() ?? .distantPast)
            }
            .sorted { $0.lastUsed > $1.lastUsed }
    }
}

/// Reads Claude Code's and Codex's session logs (JSON lines) for the History and Folders pages.
///
/// - Claude Code: `<data>/projects/<encoded folder>/<session id>.jsonl`
/// - Codex: `<data>/sessions/<yyyy>/<mm>/<dd>/rollout-<time>-<session id>.jsonl`
public enum AgentSessionLog {
    /// Only this much of each file is read for its summary: logs can run to tens of megabytes.
    public static let summaryReadLimit = 512 * 1024

    /// Session files for an agent, newest first.
    public static func sessionFiles(agentID: String, dataDirectory: String) -> [(path: String, modified: Date)] {
        let fileManager = FileManager.default
        var root: URL
        switch agentID {
        case "claude-code": root = URL(fileURLWithPath: dataDirectory).appendingPathComponent("projects")
        case "codex": root = URL(fileURLWithPath: dataDirectory).appendingPathComponent("sessions")
        default: return []
        }
        // Depth is counted against the real path: the enumerator reports resolved paths.
        root = root.resolvingSymlinksInPath()
        guard let enumerator = fileManager.enumerator(
            at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var files: [(String, Date)] = []
        for case let url as URL in enumerator {
            let depth = url.resolvingSymlinksInPath().pathComponents.count - root.pathComponents.count
            // Claude Code keeps sessions exactly one folder down; deeper files belong to subagents.
            if agentID == "claude-code", depth > 2 { enumerator.skipDescendants(); continue }
            guard url.pathExtension == "jsonl",
                  agentID != "codex" || url.lastPathComponent.hasPrefix("rollout-"),
                  let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true
            else { continue }
            files.append((url.path, values.contentModificationDate ?? .distantPast))
        }
        return files.sorted { $0.1 > $1.1 }
    }

    /// When the agent was last used, from its newest session file.
    public static func lastActivity(agentID: String, dataDirectory: String) -> Date? {
        sessionFiles(agentID: agentID, dataDirectory: dataDirectory).first?.modified
    }

    /// The summary of one session, from the start of its file.
    public static func summary(agentID: String, path: String, modified: Date) -> AgentSessionSummary? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: summaryReadLimit)) ?? Data()
        return summary(agentID: agentID, head: head, path: path, modified: modified)
    }

    public static func summary(agentID: String, head: Data, path: String, modified: Date) -> AgentSessionSummary? {
        var id: String?
        var cwd: String?
        var aiTitle: String?
        var customTitle: String?
        var firstPrompt: String?

        for object in jsonLines(head) {
            switch agentID {
            case "claude-code":
                if id == nil { id = object["sessionId"] as? String }
                if cwd == nil { cwd = object["cwd"] as? String }
                if object["type"] as? String == "ai-title", let title = object["aiTitle"] as? String { aiTitle = title }
                // A title the user gave the session (/rename) wins over the generated one.
                if object["type"] as? String == "custom-title", let title = object["customTitle"] as? String { customTitle = title }
                if firstPrompt == nil, let prompt = claudeUserPrompt(object) { firstPrompt = prompt }
            case "codex":
                let payload = object["payload"] as? [String: Any] ?? [:]
                if object["type"] as? String == "session_meta" {
                    id = payload["id"] as? String ?? payload["session_id"] as? String
                    cwd = payload["cwd"] as? String
                }
                if firstPrompt == nil, let prompt = codexMessage(object, role: "user") { firstPrompt = prompt }
            default:
                return nil
            }
            if customTitle != nil, firstPrompt != nil, cwd != nil, id != nil { break }
        }

        // Claude Code names files after the session; Codex ends them with it.
        let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let sessionID = id ?? (agentID == "codex" ? String(fileName.suffix(36)) : fileName)
        guard let title = customTitle ?? aiTitle ?? firstPrompt.map(oneLine) else { return nil } // No conversation yet.
        return AgentSessionSummary(id: sessionID, agentID: agentID, title: title,
                                   workingDirectory: cwd, updated: modified, path: path)
    }

    /// The conversation in a session file, as finished turns (at most the last `limit`).
    public static func transcript(agentID: String, data: Data, limit: Int = 40) -> [AgentTurn] {
        var turns: [(prompt: String, text: String, model: String?)] = []
        for object in jsonLines(data) {
            switch agentID {
            case "claude-code":
                guard object["isSidechain"] as? Bool != true else { continue }
                if let prompt = claudeUserPrompt(object) {
                    turns.append((prompt, "", nil))
                } else if object["type"] as? String == "assistant", !turns.isEmpty,
                          let message = object["message"] as? [String: Any] {
                    let texts = (message["content"] as? [[String: Any]] ?? [])
                        .filter { $0["type"] as? String == "text" }
                        .compactMap { $0["text"] as? String }
                    appendText(texts.joined(separator: "\n\n"), to: &turns)
                    if let model = message["model"] as? String { turns[turns.count - 1].model = model }
                }
            case "codex":
                if let prompt = codexMessage(object, role: "user") {
                    turns.append((prompt, "", nil))
                } else if let reply = codexMessage(object, role: "assistant"), !turns.isEmpty {
                    appendText(reply, to: &turns)
                }
            default:
                return []
            }
        }
        return turns.suffix(limit).enumerated().map { index, turn in
            AgentTurn(restoredID: "restored-\(index)", prompt: turn.prompt, text: turn.text, model: turn.model)
        }
    }

    // MARK: - Lines

    /// Parses each complete JSON line; a line cut off by the read limit is skipped.
    static func jsonLines(_ data: Data) -> [[String: Any]] {
        data.split(separator: UInt8(ascii: "\n")).compactMap {
            try? JSONSerialization.jsonObject(with: Data($0)) as? [String: Any]
        }
    }

    /// The text of a real user message in a Claude Code log. Tool results, command echoes and
    /// system notes (which start with "<") are not prompts.
    static func claudeUserPrompt(_ object: [String: Any]) -> String? {
        guard object["type"] as? String == "user", object["isMeta"] as? Bool != true,
              object["isSidechain"] as? Bool != true,
              let message = object["message"] as? [String: Any] else { return nil }
        let text: String?
        if let string = message["content"] as? String {
            text = string
        } else if let blocks = message["content"] as? [[String: Any]],
                  !blocks.contains(where: { $0["type"] as? String == "tool_result" }) {
            text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.first
        } else {
            text = nil
        }
        return cleanPrompt(text)
    }

    /// The text of a user or assistant message in a Codex log, skipping injected context.
    static func codexMessage(_ object: [String: Any], role: String) -> String? {
        guard object["type"] as? String == "response_item",
              let payload = object["payload"] as? [String: Any],
              payload["type"] as? String == "message", payload["role"] as? String == role,
              let content = payload["content"] as? [[String: Any]] else { return nil }
        let kind = role == "user" ? "input_text" : "output_text"
        let text = content.filter { $0["type"] as? String == kind }.compactMap { $0["text"] as? String }.joined(separator: "\n")
        return role == "user" ? cleanPrompt(text) : (text.isEmpty ? nil : text)
    }

    private static func cleanPrompt(_ text: String?) -> String? {
        guard var text = text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        // Editors and the CLI put context in tags before the user's words
        // (`<ide_opened_file>…</ide_opened_file>Fix this`); keep only the words.
        text = strippingLeadingTags(text)
        guard !text.isEmpty, !text.hasPrefix("<"), !text.hasPrefix("Caveat:") else { return nil }
        // NOTCHY appends attached paths; keep the history title to the question itself.
        if let range = text.range(of: "\n\nAttached files:\n") { return String(text[..<range.lowerBound]) }
        return text
    }

    /// Removes `<tag …>…</tag>` blocks (and self-closing tags) from the start of `text`.
    static func strippingLeadingTags(_ text: String) -> String {
        var rest = Substring(text)
        while rest.hasPrefix("<") {
            guard let close = rest.firstIndex(of: ">") else { break }
            let opening = rest[rest.index(after: rest.startIndex)..<close]
            let name = opening.prefix { !$0.isWhitespace && $0 != "/" }
            guard !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { break }
            if opening.hasSuffix("/") {
                rest = rest[rest.index(after: close)...]
            } else if let end = rest.range(of: "</\(name)>") {
                rest = rest[end.upperBound...]
            } else {
                break // An unclosed tag: not context, leave it.
            }
            rest = rest.drop { $0.isWhitespace }
        }
        return String(rest)
    }

    private static func oneLine(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.count > 120 ? String(line.prefix(119)) + "…" : line
    }

    private static func appendText(_ text: String, to turns: inout [(prompt: String, text: String, model: String?)]) {
        guard !text.isEmpty else { return }
        let current = turns[turns.count - 1].text
        turns[turns.count - 1].text = current.isEmpty ? text : current + "\n\n" + text
    }
}
