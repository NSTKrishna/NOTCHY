import Foundation

/// A coding-agent session running anywhere on this Mac (a terminal, an editor, the agent's own
/// app), followed through the log the agent writes as it works.
///
/// Its `turn` is the latest exchange rebuilt from that log: the prompt, the tools used so far
/// (with the one in progress), the reply, and whether it is still going. Nothing is guessed: a
/// session is "working" only while its log shows a turn that hasn't ended.
public struct LiveSession: Identifiable, Equatable, Sendable {
    public let id: String
    public let agentID: String
    public let path: String
    /// The title the agent gave the session (or the user did), if the log's tail mentions it.
    public let title: String?
    public let workingDirectory: String?
    /// Where it runs: "VS Code", "Terminal", "Codex app"; `nil` when the log doesn't say.
    public let host: String?
    public let turn: AgentTurn
    public let turnStarted: Date?
    /// When the step in progress began, for a command's running time.
    public let stepStarted: Date?
    /// The newest entry in the log.
    public let lastEvent: Date

    public init(id: String, agentID: String, path: String, title: String?, workingDirectory: String?, host: String?,
                turn: AgentTurn, turnStarted: Date?, stepStarted: Date?, lastEvent: Date) {
        self.id = id
        self.agentID = agentID
        self.path = path
        self.title = title
        self.workingDirectory = workingDirectory
        self.host = host
        self.turn = turn
        self.turnStarted = turnStarted
        self.stepStarted = stepStarted
        self.lastEvent = lastEvent
    }

    public var isWorking: Bool { turn.phase.isActive }

    /// The project folder's name, for lists.
    public var projectName: String? {
        workingDirectory.map { ($0 as NSString).lastPathComponent }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// A working session whose log has gone quiet this long has most likely been closed mid-turn
    /// (the window shut, the process killed): it's no longer shown as working.
    public static let quietLimit: TimeInterval = 15 * 60

    /// Whether it still counts as working at `now`.
    public func isLive(at now: Date = .now) -> Bool {
        isWorking && now.timeIntervalSince(lastEvent) < Self.quietLimit
    }
}

public enum LiveSessionLog {
    /// Only the end of a log is read: enough for the latest turn without reading megabytes.
    public static let tailLimit = 384 * 1024

    /// Reads the end of `path` and rebuilds its latest turn.
    public static func read(agentID: String, path: String, modified: Date) -> LiveSession? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(tailLimit) ? size - UInt64(tailLimit) : 0
        try? handle.seek(toOffset: start)
        var data = (try? handle.readToEnd()) ?? Data()
        // Started mid-file: the first line is a fragment.
        if start > 0, let newline = data.firstIndex(of: UInt8(ascii: "\n")) {
            data = data[data.index(after: newline)...]
        }
        return parse(agentID: agentID, tail: data, path: path, modified: modified)
    }

    public static func parse(agentID: String, tail: Data, path: String, modified: Date) -> LiveSession? {
        var state = TurnState()
        switch agentID {
        case "claude-code": readClaude(AgentSessionLog.jsonLines(tail), into: &state)
        case "codex": readCodex(AgentSessionLog.jsonLines(tail), into: &state)
        default: return nil
        }
        guard state.hasTurn else { return nil }
        let fileName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let id = state.sessionID ?? (agentID == "codex" ? String(fileName.suffix(36)) : fileName)
        let (turn, stepStarted) = state.turn()
        return LiveSession(id: id, agentID: agentID, path: path, title: state.title,
                           workingDirectory: state.cwd, host: state.host, turn: turn,
                           turnStarted: state.turnStarted, stepStarted: stepStarted,
                           lastEvent: state.lastEvent ?? modified)
    }

    // MARK: - Turn state

    private struct TurnState {
        struct Step {
            let id: String
            let title: String
            let kind: AgentStep.Kind
            let detail: AgentStep.Detail?
            var state: AgentStep.State = .running
            let started: Date?
        }
        enum Ending { case none, done, stopped, failed(String) }

        var sessionID: String?
        var cwd: String?
        var host: String?
        var title: String?
        var lastEvent: Date?

        /// The latest prompt as the agent noted it, for a turn whose start is before the tail.
        var lastPrompt: String?

        var hasTurn = false
        var turnID = ""
        var prompt = ""
        var turnStarted: Date?
        var steps: [Step] = []
        /// What was said, each with how many steps had been taken by then.
        var said: [(after: Int, text: String)] = []
        var ending = Ending.none
        /// The reply that ended the turn, so the rest of its lines aren't taken for a new turn.
        var endedMessageID: String?

        var isEnded: Bool {
            if case .none = ending { return false }
            return true
        }

        mutating func startTurn(id: String, prompt: String, at time: Date?) {
            hasTurn = true
            turnID = id
            self.prompt = prompt
            turnStarted = time
            steps = []
            said = []
            ending = .none
            endedMessageID = nil
        }

        /// A long turn can begin before the part of the log that was read: its later events still
        /// belong to a turn, whose prompt is the one the agent last noted.
        ///
        /// Work logged after a turn has ended belongs to a new turn too: the agent was set going
        /// by something other than a typed prompt (a background task finishing, a hook), which
        /// the log doesn't record as a prompt.
        mutating func ensureTurn(at time: Date?) {
            if !hasTurn {
                startTurn(id: "partial", prompt: lastPrompt ?? "", at: nil)
            } else if case .none = ending {
                return
            } else {
                startTurn(id: "continued-\(time?.timeIntervalSince1970 ?? 0)", prompt: "", at: time)
            }
        }

        mutating func startStep(id: String, title: String, kind: AgentStep.Kind, detail: AgentStep.Detail? = nil, at time: Date?) {
            ensureTurn(at: time)
            guard !steps.contains(where: { $0.id == id }) else { return }
            steps.append(Step(id: id, title: title, kind: kind, detail: detail, started: time))
        }

        mutating func say(_ text: String) {
            // Codex repeats its last message as the turn ends.
            guard !text.isEmpty, said.last?.text != text else { return }
            said.append((steps.count, text))
        }

        mutating func finishStep(id: String, failed: Bool) {
            guard let index = steps.firstIndex(where: { $0.id == id }) else { return }
            steps[index].state = failed ? .failed : .done
        }

        mutating func end(_ ending: Ending) {
            guard hasTurn, case .none = self.ending else { return }
            self.ending = ending
        }

        /// The turn as the rest of the app knows it, with when its current step began.
        func turn() -> (AgentTurn, Date?) {
            var turn = AgentTurn(id: turnID, prompt: prompt)
            var said = said[...]
            func speak(upTo count: Int) {
                while let next = said.first, next.after <= count {
                    turn.apply(.textBlockStarted)
                    turn.apply(.textDelta(next.text))
                    said.removeFirst()
                }
            }
            for (index, step) in steps.enumerated() {
                speak(upTo: index)
                turn.apply(.stepStarted(id: step.id, title: step.title, kind: step.kind, detail: step.detail))
                if step.state != .running { turn.apply(.stepFinished(id: step.id, failed: step.state == .failed)) }
            }
            speak(upTo: .max)
            switch ending {
            case .none: break
            case .done: turn.apply(.finished(result: nil))
            case .stopped: turn.stop()
            case let .failed(message): turn.apply(.failed(message: message))
            }
            let current = steps.last { $0.state == .running }
            return (turn, current?.started)
        }
    }

    // MARK: - Claude Code

    private static func readClaude(_ lines: [[String: Any]], into state: inout TurnState) {
        for object in lines {
            // Subagents' work is logged alongside; it belongs to the turn's own Task step.
            if object["isSidechain"] as? Bool == true { continue }
            let time = date(object["timestamp"])
            if let time { state.lastEvent = time }
            if let id = object["sessionId"] as? String { state.sessionID = id }
            if let cwd = object["cwd"] as? String { state.cwd = cwd }
            if let entry = object["entrypoint"] as? String, let host = claudeHost(entry), state.host == nil || host != "Script" {
                state.host = host
            }

            switch object["type"] as? String {
            case "ai-title":
                if let title = object["aiTitle"] as? String { state.title = title }
            case "last-prompt":
                if let prompt = (object["lastPrompt"] as? String).flatMap({ AgentSessionLog.strippingLeadingTags($0) }),
                   !prompt.isEmpty {
                    state.lastPrompt = prompt
                    if state.hasTurn, state.prompt.isEmpty { state.prompt = prompt }
                }
            case "custom-title":
                if let title = object["customTitle"] as? String { state.title = title }
            case "user":
                let message = object["message"] as? [String: Any] ?? [:]
                if let blocks = message["content"] as? [[String: Any]],
                   blocks.contains(where: { $0["type"] as? String == "tool_result" }) {
                    for block in blocks where block["type"] as? String == "tool_result" {
                        if let id = block["tool_use_id"] as? String {
                            state.finishStep(id: id, failed: block["is_error"] as? Bool == true)
                        }
                    }
                } else if let prompt = AgentSessionLog.claudeUserPrompt(object) {
                    if prompt.hasPrefix("[Request interrupted") {
                        state.end(.stopped)
                    } else {
                        state.startTurn(id: object["uuid"] as? String ?? UUID().uuidString, prompt: prompt, at: time)
                    }
                }
            case "assistant":
                let message = object["message"] as? [String: Any] ?? [:]
                // A reply is logged one content block per line, all with the same message id: the
                // rest of the message that ended the turn still belongs to it.
                let messageID = message["id"] as? String
                if !(state.isEnded && messageID != nil && messageID == state.endedMessageID) {
                    state.ensureTurn(at: time)
                }
                if object["isApiErrorMessage"] as? Bool == true {
                    let text = (message["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.first
                    state.end(.failed(text ?? "The request failed"))
                    continue
                }
                for block in message["content"] as? [[String: Any]] ?? [] {
                    switch block["type"] as? String {
                    case "tool_use":
                        guard let id = block["id"] as? String, let name = block["name"] as? String else { continue }
                        let input = block["input"] as? [String: Any] ?? [:]
                        state.startStep(id: id, title: ToolTitles.claude(name: name, input: input),
                                        kind: ToolTitles.claudeKind(name: name),
                                        detail: ToolTitles.claudeDetail(name: name, input: input), at: time)
                    case "text":
                        if let text = block["text"] as? String { state.say(text) }
                    default:
                        break
                    }
                }
                if message["stop_reason"] as? String == "end_turn" {
                    state.end(.done)
                    if state.endedMessageID == nil { state.endedMessageID = messageID }
                }
            case "system":
                // Written as a turn wraps up, after its hooks ran.
                if object["subtype"] as? String == "stop_hook_summary" { state.end(.done) }
            default:
                break
            }
        }
    }

    static func claudeHost(_ entrypoint: String) -> String? {
        switch entrypoint {
        case "claude-vscode": "VS Code"
        case "cli": "Terminal"
        case "claude-desktop": "Claude app"
        case "sdk-cli", "sdk-ts", "sdk-py": "Script"
        default: nil
        }
    }

    // MARK: - Codex

    private static func readCodex(_ lines: [[String: Any]], into state: inout TurnState) {
        for object in lines {
            let time = date(object["timestamp"])
            if let time { state.lastEvent = time }
            let payload = object["payload"] as? [String: Any] ?? [:]
            switch (object["type"] as? String, payload["type"] as? String) {
            case ("session_meta", _):
                state.sessionID = payload["id"] as? String ?? payload["session_id"] as? String
                if let cwd = payload["cwd"] as? String { state.cwd = cwd }
                state.host = codexHost(payload["originator"] as? String)
            case ("turn_context", _):
                if let cwd = payload["cwd"] as? String { state.cwd = cwd }
            case ("event_msg", "task_started"):
                state.startTurn(id: payload["turn_id"] as? String ?? UUID().uuidString, prompt: "", at: time)
            case ("event_msg", "task_complete"):
                if let last = payload["last_agent_message"] as? String { state.say(last) }
                state.end(.done)
            case ("event_msg", "turn_aborted"):
                state.end(.stopped)
            case ("event_msg", "error"):
                state.end(.failed(payload["message"] as? String ?? "Codex reported an error"))
            case ("event_msg", "item_completed"):
                if (payload["item"] as? [String: Any])?["type"] as? String != "UserMessage" { state.ensureTurn(at: time) }
                readCodexItem(payload["item"] as? [String: Any] ?? [:], at: time, into: &state)
            case ("response_item", "message"):
                // Older logs carry the prompt only as a message.
                if state.hasTurn, state.prompt.isEmpty, let prompt = AgentSessionLog.codexMessage(object, role: "user") {
                    state.prompt = prompt
                }
            case ("response_item", "function_call"), ("response_item", "custom_tool_call"), ("response_item", "local_shell_call"):
                // Logged when the tool is called; its output follows when it's done.
                guard let id = payload["call_id"] as? String else { continue }
                let (title, kind) = codexCallTitle(payload)
                state.startStep(id: id, title: title, kind: kind, detail: codexCallDetail(payload), at: time)
            case ("response_item", "function_call_output"), ("response_item", "custom_tool_call_output"):
                if let id = payload["call_id"] as? String { state.finishStep(id: id, failed: false) }
            default:
                break
            }
        }
    }

    private static func readCodexItem(_ item: [String: Any], at time: Date?, into state: inout TurnState) {
        let id = item["id"] as? String ?? UUID().uuidString
        switch item["type"] as? String {
        case "UserMessage":
            let text = (item["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if state.hasTurn, let text, let prompt = cleanCodexPrompt(text) { state.prompt = prompt }
        case "AgentMessage":
            let text = (item["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if let text { state.say(text) }
        case "CommandExecution":
            let command = (item["command"] as? [String])?.last ?? item["command"] as? String
            state.startStep(id: id, title: "Running " + quoted(command), kind: .command, at: time)
            state.finishStep(id: id, failed: (item["exit_code"] as? Int).map { $0 != 0 } ?? false)
        case "FileChange":
            state.startStep(id: id, title: "Editing files", kind: .edit, at: time)
            state.finishStep(id: id, failed: false)
        case "McpToolCall":
            let name = [item["server"] as? String, item["tool"] as? String].compactMap { $0 }.joined(separator: ".")
            state.startStep(id: id, title: "Using " + (name.isEmpty ? "a tool" : name), kind: .other, at: time)
            state.finishStep(id: id, failed: false)
        case "Extension" where (item["kind"] as? String) == "web.search":
            state.startStep(id: id, title: "Searching the web for " + quoted(item["query"] as? String), kind: .web, at: time)
            state.finishStep(id: id, failed: false)
        default:
            break
        }
    }

    /// The files a patch changes.
    static func codexCallDetail(_ payload: [String: Any]) -> AgentStep.Detail? {
        guard payload["name"] as? String == "apply_patch" else { return nil }
        let edits = FileEdit.patch(payload["input"] as? String ?? payload["arguments"] as? String ?? "")
        return edits.isEmpty ? nil : .edits(edits)
    }

    static func codexCallTitle(_ payload: [String: Any]) -> (String, AgentStep.Kind) {
        let name = payload["name"] as? String ?? ""
        var arguments: [String: Any] = [:]
        if let json = payload["arguments"] as? String, let data = json.data(using: .utf8) {
            arguments = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        }
        let command = (arguments["command"] as? [String])?.last ?? arguments["command"] as? String ?? arguments["cmd"] as? String
        switch name {
        case "shell", "exec_command", "local_shell", "container.exec":
            return (command.map { "Running " + quoted($0) } ?? "Running a command", .command)
        case "apply_patch":
            return ("Editing files", .edit)
        case "update_plan":
            return ("Updating the plan", .plan)
        case "exec":
            return ("Running a script", .command)
        case "web_search":
            return ("Searching the web", .web)
        default:
            return (name.isEmpty ? "Working" : "Using " + name, .other)
        }
    }

    static func codexHost(_ originator: String?) -> String? {
        guard let originator = originator?.lowercased() else { return nil }
        if originator.contains("vscode") { return "VS Code" }
        if originator.contains("desktop") || originator.contains("app") { return "Codex app" }
        if originator.contains("exec") || originator.contains("cli") { return "Terminal" }
        return nil
    }

    private static func cleanCodexPrompt(_ text: String) -> String? {
        let trimmed = AgentSessionLog.strippingLeadingTags(text.trimmingCharacters(in: .whitespacesAndNewlines))
        return trimmed.isEmpty || trimmed.hasPrefix("<") ? nil : trimmed
    }

    // MARK: - Helpers

    private static func quoted(_ text: String?) -> String {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return "a command" }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return "“" + (line.count > 60 ? String(line.prefix(59)) + "…" : line) + "”"
    }

    nonisolated(unsafe) private static let isoFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    nonisolated(unsafe) private static let iso: ISO8601DateFormatter = ISO8601DateFormatter()

    static func date(_ value: Any?) -> Date? {
        guard let string = value as? String else { return nil }
        return isoFractional.date(from: string) ?? iso.date(from: string)
    }
}
