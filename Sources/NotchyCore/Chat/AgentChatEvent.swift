import Foundation

/// Something that happened while an agent answered, normalised across agents.
public enum AgentChatEvent: Equatable, Sendable {
    /// The agent's own conversation id (for follow-ups) and, if it says, the model in use.
    case sessionStarted(id: String, model: String?)
    /// The agent began a new block of reply text (after a tool call, for example).
    case textBlockStarted
    /// More reply text.
    case textDelta(String)
    /// The agent started doing something visible: reading a file, running a command, searching.
    case stepStarted(id: String, title: String, kind: AgentStep.Kind = .other, detail: AgentStep.Detail? = nil)
    case stepFinished(id: String, failed: Bool)
    /// The turn ended normally. `result` is the full reply, when the agent reports one.
    case finished(result: String?)
    case failed(message: String)
    /// The agent needs the user's permission before it can continue.
    case approvalRequested(ApprovalRequest)
    /// A pending approval was answered, expired, or withdrawn by the agent.
    case approvalResolved(id: String, approved: Bool)
    /// The agent asked the user a question and is waiting for the answer.
    case questionAsked(UserQuestion)
    /// A pending question was answered, skipped, or withdrawn by the agent.
    case questionResolved(id: String)
    /// The account's usage limit stopped the turn.
    case usageLimitReached(message: String)
    /// The turn was cancelled (by the user, or because its session ended).
    case cancelled
}

/// One step of an agent's work, as shown under "Thought process".
public struct AgentStep: Identifiable, Equatable, Sendable {
    public enum State: Equatable, Sendable { case running, done, failed }

    /// What sort of work the step is, for the closed notch's activity indicator.
    public enum Kind: Equatable, Sendable {
        case read, search, edit, command, web, plan, subagent, other
    }

    /// More than fits in the title, for anyone who wants to look.
    public enum Detail: Equatable, Sendable {
        case edits([FileEdit])
        /// The whole command, when the title only describes it or cuts it short.
        case command(String)
    }

    public let id: String
    public let title: String
    public var state: State
    public let kind: Kind
    public let detail: Detail?

    public init(id: String, title: String, state: State = .running, kind: Kind = .other, detail: Detail? = nil) {
        self.id = id
        self.title = title
        self.state = state
        self.kind = kind
        self.detail = detail
    }

    /// The title once it's over: "Reading main.swift" becomes "Read main.swift".
    public var pastTitle: String {
        for (doing, did) in [("Reading ", "Read "), ("Editing ", "Edited "), ("Running ", "Ran "), ("Searching ", "Searched "),
                             ("Finding ", "Looked for "), ("Using ", "Used "), ("Updating ", "Updated ")] where title.hasPrefix(doing) {
            return did + title.dropFirst(doing.count)
        }
        return title
    }

    public var edits: [FileEdit] {
        if case let .edits(edits)? = detail { edits } else { [] }
    }
}

/// One prompt and the agent's answer to it, built up from `AgentChatEvent`s.
public struct AgentTurn: Identifiable, Equatable, Sendable {
    /// The turn's state. Active phases can move between each other; the rest are terminal and
    /// ignore anything that arrives late.
    ///
    ///     thinking ⇄ streaming
    ///     thinking/streaming ⇄ waitingForApproval
    ///     any active → done | failed | usageLimited | stopped
    public enum Phase: Equatable, Sendable {
        /// Sent; nothing back yet, or the agent is working between replies.
        case thinking
        /// Reply text is arriving.
        case streaming
        /// The agent asked for permission, or asked a question, and is waiting for the user.
        case waitingForApproval
        case done
        /// Cancelled by the user or because the session ended.
        case stopped
        case failed(String)
        case usageLimited(String)

        public var isActive: Bool {
            self == .thinking || self == .streaming || self == .waitingForApproval
        }
    }

    public let id: String
    public let prompt: String
    /// Paths of files attached to the prompt.
    public let attachments: [String]
    public private(set) var steps: [AgentStep] = []
    /// How much of the reply (in UTF-8) was there when each step began, so the two can be shown in
    /// the order they happened.
    private var stepOffsets: [Int] = []
    /// Approvals the agent is waiting on, oldest first.
    public private(set) var pendingApprovals: [ApprovalRequest] = []
    /// Questions the agent is waiting on, oldest first.
    public private(set) var pendingQuestions: [UserQuestion] = []
    public private(set) var text = ""
    public private(set) var phase: Phase = .thinking
    public private(set) var model: String?

    public init(id: String, prompt: String, attachments: [String] = []) {
        self.id = id
        self.prompt = prompt
        self.attachments = attachments
    }

    /// A finished turn read back from a saved session.
    public init(restoredID: String, prompt: String, text: String, model: String?) {
        self.id = restoredID
        self.prompt = prompt
        self.attachments = []
        self.text = text
        self.model = model
        self.phase = .done
    }

    /// The step in progress, for the "Thinking…" line and the closed notch's preview.
    public var currentStep: AgentStep? { steps.last { $0.state == .running } }

    public mutating func apply(_ event: AgentChatEvent) {
        guard phase.isActive else { return } // A finished turn ignores stragglers.
        switch event {
        case let .sessionStarted(_, model):
            if let model { self.model = model }
        case .textBlockStarted:
            if !text.isEmpty, !text.hasSuffix("\n\n") {
                text += text.hasSuffix("\n") ? "\n" : "\n\n"
            }
        case let .textDelta(delta):
            text += delta
            if !text.isEmpty, !isWaitingForUser { phase = .streaming }
        case let .stepStarted(id, title, kind, detail):
            if let index = steps.firstIndex(where: { $0.id == id }) {
                steps[index] = AgentStep(id: id, title: title, state: steps[index].state, kind: kind,
                                         detail: detail ?? steps[index].detail)
            } else {
                steps.append(AgentStep(id: id, title: title, kind: kind, detail: detail))
                stepOffsets.append(text.utf8.count)
            }
        case let .stepFinished(id, failed):
            if let index = steps.firstIndex(where: { $0.id == id }) {
                steps[index].state = failed ? .failed : .done
            }
        case let .finished(result):
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let result {
                text = result
            }
            finishSteps()
            phase = .done
        case let .failed(message):
            finishSteps()
            phase = .failed(message)
        case let .approvalRequested(request):
            guard !pendingApprovals.contains(where: { $0.id == request.id }) else { return }
            pendingApprovals.append(request)
            phase = .waitingForApproval
        case let .approvalResolved(id, _):
            pendingApprovals.removeAll { $0.id == id }
            resumeIfAnswered()
        case let .questionAsked(question):
            guard !pendingQuestions.contains(where: { $0.id == question.id }) else { return }
            pendingQuestions.append(question)
            phase = .waitingForApproval
        case let .questionResolved(id):
            pendingQuestions.removeAll { $0.id == id }
            resumeIfAnswered()
        case let .usageLimitReached(message):
            finishSteps()
            phase = .usageLimited(message)
        case .cancelled:
            stop()
        }
        if !phase.isActive {
            pendingApprovals.removeAll()
            pendingQuestions.removeAll()
        }
    }

    private var isWaitingForUser: Bool { !pendingApprovals.isEmpty || !pendingQuestions.isEmpty }

    private mutating func resumeIfAnswered() {
        if !isWaitingForUser, phase == .waitingForApproval {
            phase = text.isEmpty ? .thinking : .streaming
        }
    }

    /// The user pressed stop.
    public mutating func stop() {
        guard phase.isActive else { return }
        finishSteps()
        pendingApprovals.removeAll()
        pendingQuestions.removeAll()
        phase = .stopped
    }

    private mutating func finishSteps() {
        for index in steps.indices where steps[index].state == .running {
            steps[index].state = .done
        }
    }
}

// MARK: - In order

extension AgentTurn {
    /// A stretch of the turn: something the agent said, or steps it took one after another.
    public enum Segment: Equatable, Sendable {
        case text(String)
        case steps([AgentStep])
    }

    /// What was said and done, in the order it happened.
    public var segments: [Segment] {
        var segments: [Segment] = [], start = text.utf8.startIndex, run: [AgentStep] = []
        func say(upTo end: String.Index) {
            let said = text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines)
            start = end
            guard !said.isEmpty else { return }
            if !run.isEmpty { segments.append(.steps(run)); run = [] }
            segments.append(.text(said))
        }
        for (step, offset) in zip(steps, stepOffsets) {
            say(upTo: text.utf8.index(text.utf8.startIndex, offsetBy: offset, limitedBy: text.utf8.endIndex) ?? text.utf8.endIndex)
            run.append(step)
        }
        say(upTo: text.utf8.endIndex)
        if !run.isEmpty { segments.append(.steps(run)) }
        return segments
    }

    /// The turn as it's read: what matters in full, and the work that led there put aside.
    public enum Part: Equatable, Sendable {
        case text(String)
        case steps([AgentStep])
        /// Steps and the short remarks between them, to be folded into one line.
        case work([Segment])
    }

    /// While the agent works, the latest of it is in view. Once it's done, only its answer is,
    /// with anything else substantial it wrote along the way.
    public var parts: [Part] {
        let segments = segments
        var parts: [Part] = [], work: [Segment] = []
        func fold() {
            if !work.isEmpty { parts.append(.work(work)) }
            work = []
        }
        if phase.isActive {
            let recent = 4
            if segments.count > recent + 1 { parts.append(.work(Array(segments.dropLast(recent)))) }
            for segment in segments.count > recent + 1 ? segments.suffix(recent) : segments[...] {
                switch segment {
                case let .text(text): parts.append(.text(text))
                case let .steps(steps): parts.append(.steps(steps))
                }
            }
            return parts
        }
        let answer = segments.lastIndex { if case .text = $0 { true } else { false } }
        for (index, segment) in segments.enumerated() {
            if case let .text(text) = segment, index == answer || !Self.isRemark(text) {
                fold()
                parts.append(.text(text))
            } else {
                work.append(segment)
            }
        }
        fold()
        return parts
    }

    /// What it said that isn't a passing remark, for copying.
    public var answer: String {
        parts.compactMap { if case let .text(text) = $0 { text } else { nil } }.joined(separator: "\n\n")
    }

    /// "Now the tests.": said between steps, not worth keeping in view once the answer is there.
    private static func isRemark(_ text: String) -> Bool {
        text.utf8.count <= 400 && !text.contains("```") && !text.hasPrefix("#") && !text.contains("\n#") && !text.contains("\n|")
    }

    /// Every file the turn changed.
    public var changes: [FileEdit] {
        FileEdit.merged(steps.filter { $0.state != .failed }.flatMap(\.edits))
    }
}
