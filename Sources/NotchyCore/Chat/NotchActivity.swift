import Foundation

/// What the closed notch's activity indicator shows for a turn: a live detail line on top, and
/// a label with a coloured pixel grid underneath.
///
/// Built from real agent events, never invented: "Read Package.swift · 4 files" is the file the
/// agent is reading and how many it has read this turn.
public struct NotchActivity: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case thinking, reading, planning, writing, terminal, responding, success, failed, stopped
        /// The agent is waiting for the user to approve something.
        case waiting
        /// The account's usage limit stopped the turn.
        case limited
    }

    public let kind: Kind
    /// The live line: what is happening right now.
    public let detail: String
    /// A dimmer suffix to the live line: a count, or how long a command has run.
    public let meta: String?
    /// The label beside the pixel grid.
    public let label: String

    public init(kind: Kind, detail: String, meta: String?, label: String) {
        self.kind = kind
        self.detail = detail
        self.meta = meta
        self.label = label
    }

    /// - Parameters:
    ///   - stepStarted: when the current step began, for a command's running time.
    public static func from(_ turn: AgentTurn, stepStarted: Date? = nil, now: Date = .now) -> NotchActivity {
        switch turn.phase {
        case .done:
            return NotchActivity(kind: .success, detail: firstLine(turn.text) ?? "Task completed", meta: nil, label: "Done")
        case .stopped:
            return NotchActivity(kind: .stopped, detail: "Stopped before it finished", meta: nil, label: "Stopped")
        case let .failed(message):
            return NotchActivity(kind: .failed, detail: firstLine(message) ?? "Something went wrong", meta: nil, label: "Failed")
        case let .usageLimited(message):
            return NotchActivity(kind: .limited, detail: firstLine(message) ?? "Usage limit reached", meta: nil, label: "Usage limit")
        case .waitingForApproval:
            if turn.pendingApprovals.isEmpty, let question = turn.pendingQuestions.first {
                return NotchActivity(kind: .waiting, detail: firstLine(question.question) ?? "Waiting for your answer",
                                     meta: nil, label: "Has a question")
            }
            let request = turn.pendingApprovals.first
            let more = turn.pendingApprovals.count > 1 ? "+\(turn.pendingApprovals.count - 1) more" : nil
            return NotchActivity(kind: .waiting, detail: request?.title ?? "Waiting for your approval", meta: more,
                                 label: "Needs approval")
        case .thinking, .streaming:
            if let step = turn.currentStep {
                return from(step: step, in: turn, started: stepStarted, now: now)
            }
            if turn.phase == .streaming {
                return NotchActivity(kind: .responding, detail: lastWords(turn.text), meta: nil, label: "Writing reply")
            }
            // Between tool calls: keep what it just did in view while it decides what's next.
            if let last = turn.steps.last {
                return NotchActivity(kind: .thinking, detail: last.title,
                                     meta: turn.steps.count > 1 ? "\(turn.steps.count) steps" : nil, label: "Thinking")
            }
            return NotchActivity(kind: .thinking, detail: "Working on “\(clip(firstLine(turn.prompt) ?? "your request", 34))”",
                                 meta: nil, label: "Thinking")
        }
    }

    private static func from(step: AgentStep, in turn: AgentTurn, started: Date?, now: Date) -> NotchActivity {
        let count = turn.steps.filter { $0.kind == step.kind }.count
        switch step.kind {
        case .read:
            return NotchActivity(kind: .reading, detail: replacingVerb(step.title, "Reading", with: "Read"),
                                 meta: count > 1 ? "\(count) files" : nil, label: "Reading files")
        case .search:
            return NotchActivity(kind: .reading, detail: step.title,
                                 meta: count > 1 ? "\(count) searches" : nil, label: "Searching code")
        case .web:
            return NotchActivity(kind: .reading, detail: step.title, meta: nil, label: "Searching the web")
        case .edit:
            return NotchActivity(kind: .writing, detail: replacingVerb(step.title, "Editing", with: "Update"),
                                 meta: count > 1 ? "\(count) edits" : nil, label: "Writing code")
        case .command:
            let command = replacingVerb(step.title, "Running", with: "")
                .trimmingCharacters(in: CharacterSet(charactersIn: " “”\""))
            let seconds = started.map { max(0, Int(now.timeIntervalSince($0))) }
            return NotchActivity(kind: .terminal, detail: "> " + command,
                                 meta: seconds.map { $0 < 60 ? "\($0)s" : "\($0 / 60)m \($0 % 60)s" },
                                 label: "Running commands")
        case .plan:
            return NotchActivity(kind: .planning, detail: step.title, meta: nil, label: "Drafting plan")
        case .subagent:
            return NotchActivity(kind: .planning, detail: step.title, meta: nil, label: "Delegating")
        case .other:
            return NotchActivity(kind: .planning, detail: step.title, meta: nil, label: "Working")
        }
    }

    /// One word for the compact closed notch: "Thinking", "Running", "Done", "Needs you".
    public var state: String { Self.state(of: kind) }

    public static func state(of kind: Kind) -> String {
        switch kind {
        case .thinking: "Thinking"
        case .reading: "Reading"
        case .planning: "Planning"
        case .writing: "Writing"
        case .terminal: "Running"
        case .responding: "Replying"
        case .success: "Done"
        case .failed: "Failed"
        case .stopped: "Stopped"
        case .waiting: "Needs you"
        case .limited: "Limit"
        }
    }

    /// Every state word, for sizing the closed notch once so it never twitches between them.
    public static let allStates: [String] = [Kind.thinking, .reading, .planning, .writing, .terminal, .responding,
                                             .success, .failed, .stopped, .waiting, .limited].map(state(of:))

    // MARK: - Text

    private static func replacingVerb(_ title: String, _ verb: String, with replacement: String) -> String {
        guard title.hasPrefix(verb + " ") else { return title }
        let rest = title.dropFirst(verb.count + 1)
        return replacement.isEmpty ? String(rest) : replacement + " " + rest
    }

    /// The first non-empty line, without markdown markers.
    static func firstLine(_ text: String) -> String? {
        text.split(whereSeparator: \.isNewline)
            .map { plain($0) }
            .first { !$0.isEmpty }
            .map { clip($0, 60) }
    }

    /// The end of what's been written so far, for a reply that is still streaming.
    static func lastWords(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).map { plain($0) }.last { !$0.isEmpty } ?? ""
        guard line.count > 46 else { return line.isEmpty ? "Writing…" : line }
        let tail = line.suffix(45)
        // Start on a word boundary.
        let start = tail.firstIndex(of: " ").map { tail.index(after: $0) } ?? tail.startIndex
        return "…" + tail[start...]
    }

    private static func plain<S: StringProtocol>(_ line: S) -> String {
        var text = line.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
            .trimmingCharacters(in: .whitespaces)
        while let first = text.first, "#>-*•".contains(first) {
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        return text
    }

    private static func clip(_ text: String, _ length: Int) -> String {
        text.count > length ? String(text.prefix(length - 1)) + "…" : text
    }
}
