import Foundation

/// How to hold a conversation with an agent's CLI in non-interactive mode: what to run, and how
/// to read what it prints. The prompt always goes in on standard input, so text that starts
/// with "-" can never be mistaken for an option.
public enum AgentChatBackend: String, Sendable, CaseIterable {
    case claudeCode
    case codex
    /// Gemini CLI, through the Agent Client Protocol (`gemini --acp`).
    case gemini
    /// Cursor's CLI, through the Agent Client Protocol.
    case cursor

    /// The backend for a catalog agent, or `nil` if NOTCHY can't chat with it yet.
    public init?(agentID: String) {
        switch agentID {
        case "claude-code": self = .claudeCode
        case "codex": self = .codex
        case "gemini-cli": self = .gemini
        case "cursor": self = .cursor
        default: return nil
        }
    }

    /// The agent's name, for "Codex is waiting".
    public var displayName: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini"
        case .cursor: "Cursor"
        }
    }

    /// Whether the agent is driven through the Agent Client Protocol (`ACPSession`): one adapter
    /// for every agent that speaks it, with nothing of the agent's own to parse.
    public var speaksACP: Bool { self == .gemini || self == .cursor }

    /// Arguments for one turn. `sessionID` continues an earlier conversation; `model` and
    /// `effort` override the agent's own defaults when set.
    ///
    /// Both agents run with their safe defaults: Claude Code's normal permission mode (tools
    /// that need approval are refused, since there is no one to ask) and Codex's read-only
    /// sandbox. Approving actions from the notch is a later step.
    public func arguments(sessionID: String?, workingDirectory: String,
                          model: String? = nil, effort: String? = nil) -> [String] {
        switch self {
        case .claudeCode:
            var arguments = ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"]
            if let model { arguments += ["--model", model] }
            if let effort { arguments += ["--effort", effort] }
            if let sessionID { arguments += ["--resume", sessionID] }
            return arguments
        case .codex:
            var arguments = ["exec", "--json", "--skip-git-repo-check", "--sandbox", "read-only",
                             "--cd", workingDirectory]
            if let model { arguments += ["--model", model] }
            if let effort { arguments += ["-c", "model_reasoning_effort=\"\(effort)\""] }
            if let sessionID { arguments += ["resume", sessionID] }
            return arguments + ["-"]
        case .gemini:
            // The folder is the one the user chose in Perch, so it is trusted for the session; without
            // that Gemini refuses to work in a folder it hasn't been opened in before.
            return ["--acp", "--skip-trust"]
        case .cursor:
            return ["acp"]
        }
    }

    /// The models on offer. Codex's come from its own cache and config files.
    public func modelMenu(codexModelsCache: Data?, codexConfig: String?) -> AgentModelMenu {
        switch self {
        case .claudeCode: AgentModels.claudeMenu()
        case .codex: AgentModels.codexMenu(modelsCache: codexModelsCache, config: codexConfig)
        case .gemini, .cursor: .empty // The agent's own default; ACP's model choice isn't settled yet.
        }
    }

    public func makeParser() -> AgentStreamParser {
        AgentStreamParser(backend: self)
    }
}

/// Turns the CLI's JSON lines into `AgentChatEvent`s.
public struct AgentStreamParser: Sendable {
    public let backend: AgentChatBackend
    /// Claude Code repeats streamed text in its final `assistant` message; once deltas have
    /// arrived, that copy is ignored.
    private var sawTextDeltas = false
    private var failed = false

    init(backend: AgentChatBackend) {
        self.backend = backend
    }

    public mutating func parse(line: String) -> [AgentChatEvent] {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String
        else { return [] }
        let events = switch backend {
        case .claudeCode: parseClaude(type: type, object)
        case .codex: parseCodex(type: type, object)
        case .gemini, .cursor: [AgentChatEvent]() // Not read line by line: see `ACPSession`.
        }
        // Codex reports one failure twice ("error", then "turn.failed"); keep the first.
        return events.filter { event in
            guard case .failed = event else { return true }
            defer { failed = true }
            return !failed
        }
    }

    // MARK: Claude Code (`claude -p --output-format stream-json --include-partial-messages`)

    private mutating func parseClaude(type: String, _ object: [String: Any]) -> [AgentChatEvent] {
        switch type {
        case "system":
            guard object["subtype"] as? String == "init", let id = object["session_id"] as? String else { return [] }
            return [.sessionStarted(id: id, model: object["model"] as? String)]

        case "stream_event":
            guard let event = object["event"] as? [String: Any] else { return [] }
            switch event["type"] as? String {
            case "content_block_start":
                let block = event["content_block"] as? [String: Any]
                return block?["type"] as? String == "text" ? [.textBlockStarted] : []
            case "content_block_delta":
                let delta = event["delta"] as? [String: Any]
                guard delta?["type"] as? String == "text_delta", let text = delta?["text"] as? String else { return [] }
                sawTextDeltas = true
                return [.textDelta(text)]
            default:
                return []
            }

        case "assistant":
            let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            return content.flatMap { block -> [AgentChatEvent] in
                switch block["type"] as? String {
                case "tool_use":
                    guard let id = block["id"] as? String else { return [] }
                    let name = block["name"] as? String ?? "Tool"
                    let input = block["input"] as? [String: Any] ?? [:]
                    return [.stepStarted(id: id, title: ToolTitles.claude(name: name, input: input),
                                         kind: ToolTitles.claudeKind(name: name), detail: ToolTitles.claudeDetail(name: name, input: input))]
                case "text" where !sawTextDeltas:
                    guard let text = block["text"] as? String else { return [] }
                    return [.textBlockStarted, .textDelta(text)]
                default:
                    return []
                }
            }

        case "user":
            let content = (object["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            return content.compactMap { block in
                guard block["type"] as? String == "tool_result", let id = block["tool_use_id"] as? String else { return nil }
                return .stepFinished(id: id, failed: block["is_error"] as? Bool ?? false)
            }

        case "result":
            let result = object["result"] as? String
            if object["is_error"] as? Bool == true || (object["subtype"] as? String ?? "success") != "success" {
                return [.failed(message: result ?? "Claude Code stopped with an error.")]
            }
            return [.finished(result: result)]

        default:
            return []
        }
    }

    // MARK: Codex (`codex exec --json`)

    private func parseCodex(type: String, _ object: [String: Any]) -> [AgentChatEvent] {
        switch type {
        case "thread.started":
            guard let id = object["thread_id"] as? String else { return [] }
            return [.sessionStarted(id: id, model: nil)]

        case "item.started", "item.updated", "item.completed":
            guard let item = object["item"] as? [String: Any],
                  let itemType = item["type"] as? String
            else { return [] }
            let id = item["id"] as? String ?? UUID().uuidString
            let completed = type == "item.completed"

            if itemType == "agent_message" || itemType == "assistant_message" {
                guard completed, let text = item["text"] as? String else { return [] }
                return [.textBlockStarted, .textDelta(text)]
            }
            guard let title = ToolTitles.codex(itemType: itemType, item: item) else { return [] }
            if completed {
                let status = item["status"] as? String
                let exitCode = item["exit_code"] as? Int
                let failed = status == "failed" || status == "declined" || (exitCode.map { $0 != 0 } ?? false)
                return [.stepStarted(id: id, title: title, kind: ToolTitles.codexKind(itemType: itemType)),
                        .stepFinished(id: id, failed: failed)]
            }
            return [.stepStarted(id: id, title: title, kind: ToolTitles.codexKind(itemType: itemType))]

        case "turn.completed":
            return [.finished(result: nil)]

        case "turn.failed":
            let error = object["error"] as? [String: Any]
            return [.failed(message: error?["message"] as? String ?? "Codex stopped with an error.")]

        case "error":
            return [.failed(message: object["message"] as? String ?? "Codex reported an error.")]

        default:
            return []
        }
    }
}

/// Short, human descriptions of what a tool call is doing: "Reading Package.swift".
enum ToolTitles {
    static func claude(name: String, input: [String: Any]) -> String {
        let string = { (key: String) in (input[key] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } }
        switch name {
        case "Read": return "Reading " + fileName(string("file_path"))
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "Editing " + fileName(string("file_path") ?? string("notebook_path"))
        case "Bash": return string("description").map(capitalisedFirst) ?? "Running " + quoted(string("command"))
        case "Grep": return "Searching for " + quoted(string("pattern"))
        case "Glob": return "Finding " + quoted(string("pattern"))
        case "WebSearch": return "Searching the web for " + quoted(string("query"))
        case "WebFetch": return "Reading " + (string("url").flatMap { URL(string: $0)?.host } ?? "a web page")
        case "Task", "Agent": return string("description").map(capitalisedFirst) ?? "Running a subagent"
        case "TodoWrite": return "Updating the plan"
        case ApprovalBridgeHelper.qualifiedQuestionToolName: return "Asking you a question"
        default:
            // MCP tools are named mcp__server__tool.
            let parts = name.split(separator: "_", omittingEmptySubsequences: true)
            return name.hasPrefix("mcp__") && parts.count >= 3 ? "Using \(parts[1]) · \(parts.dropFirst(2).joined(separator: "_"))" : "Using \(name)"
        }
    }

    /// The change an edit makes, or a command the title doesn't show in full.
    static func claudeDetail(name: String, input: [String: Any]) -> AgentStep.Detail? {
        switch name {
        case "Edit", "MultiEdit":
            guard let path = input["file_path"] as? String else { return nil }
            let edits = (input["edits"] as? [[String: Any]] ?? [input]).compactMap { edit -> FileEdit? in
                guard let old = edit["old_string"] as? String, let new = edit["new_string"] as? String else { return nil }
                return FileEdit(path: path, old: old, new: new)
            }
            return edits.isEmpty ? nil : .edits(FileEdit.merged(edits))
        case "Write":
            guard let path = input["file_path"] as? String, let content = input["content"] as? String else { return nil }
            return .edits([FileEdit(path: path, old: "", new: content)])
        case "Bash":
            return commandDetail(input["command"] as? String, title: claude(name: name, input: input))
        default:
            return nil
        }
    }

    static func commandDetail(_ command: String?, title: String) -> AgentStep.Detail? {
        guard let command = command?.trimmingCharacters(in: .whitespacesAndNewlines), !command.isEmpty,
              !title.contains(command) else { return nil }
        return .command(command.count > 4000 ? String(command.prefix(4000)) + "…" : command)
    }

    static func claudeKind(name: String) -> AgentStep.Kind {
        switch name {
        case "Read", "NotebookRead": .read
        case "Grep", "Glob", "LS": .search
        case "Edit", "MultiEdit", "Write", "NotebookEdit": .edit
        case "Bash", "BashOutput": .command
        case "WebSearch", "WebFetch": .web
        case "TodoWrite", "ExitPlanMode": .plan
        case "Task", "Agent": .subagent
        default: .other
        }
    }

    static func codexKind(itemType: String) -> AgentStep.Kind {
        switch itemType {
        case "command_execution": .command
        case "web_search": .web
        case "file_change": .edit
        case "todo_list": .plan
        default: .other
        }
    }

    static func codex(itemType: String, item: [String: Any]) -> String? {
        switch itemType {
        case "command_execution": return "Running " + quoted(item["command"] as? String)
        case "web_search": return "Searching the web for " + quoted(item["query"] as? String)
        case "file_change":
            let changes = item["changes"] as? [[String: Any]] ?? []
            let paths = changes.compactMap { $0["path"] as? String }
            return paths.count == 1 ? "Editing " + fileName(paths[0]) : "Editing \(max(paths.count, 1)) files"
        case "mcp_tool_call":
            return "Using " + ([item["server"] as? String, item["tool"] as? String].compactMap { $0 }.joined(separator: " · "))
        case "todo_list": return "Updating the plan"
        default: return nil // reasoning and anything unknown stay out of the step list
        }
    }

    private static func fileName(_ path: String?) -> String {
        guard let path, !path.isEmpty else { return "a file" }
        return (path as NSString).lastPathComponent
    }

    private static func quoted(_ text: String?) -> String {
        guard var text = text?.replacingOccurrences(of: "\n", with: " "), !text.isEmpty else { return "…" }
        // Codex wraps commands as `/bin/zsh -lc '…'`; show the command itself.
        if let range = text.range(of: #"^/bin/(ba|z)?sh -l?c "#, options: .regularExpression) {
            text = String(text[range.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
        }
        return "“" + (text.count > 60 ? text.prefix(59) + "…" : text) + "”"
    }

    private static func capitalisedFirst(_ text: String) -> String {
        text.prefix(1).uppercased() + text.dropFirst()
    }
}
