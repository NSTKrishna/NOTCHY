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
    case stepStarted(id: String, title: String, kind: AgentStep.Kind = .other)
    case stepFinished(id: String, failed: Bool)
    /// The turn ended normally. `result` is the full reply, when the agent reports one.
    case finished(result: String?)
    case failed(message: String)
    /// The agent needs the user's permission before it can continue.
    case approvalRequested(ApprovalRequest)
    /// A pending approval was answered, expired, or withdrawn by the agent.
    case approvalResolved(id: String, approved: Bool)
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

    public let id: String
    public let title: String
    public var state: State
    public let kind: Kind

    public init(id: String, title: String, state: State = .running, kind: Kind = .other) {
        self.id = id
        self.title = title
        self.state = state
        self.kind = kind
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
        /// The agent asked for permission and is waiting for the user.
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
    /// Approvals the agent is waiting on, oldest first.
    public private(set) var pendingApprovals: [ApprovalRequest] = []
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
            if !text.isEmpty, pendingApprovals.isEmpty { phase = .streaming }
        case let .stepStarted(id, title, kind):
            if let index = steps.firstIndex(where: { $0.id == id }) {
                steps[index] = AgentStep(id: id, title: title, state: steps[index].state, kind: kind)
            } else {
                steps.append(AgentStep(id: id, title: title, kind: kind))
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
            if pendingApprovals.isEmpty, phase == .waitingForApproval {
                phase = text.isEmpty ? .thinking : .streaming
            }
        case let .usageLimitReached(message):
            finishSteps()
            phase = .usageLimited(message)
        case .cancelled:
            stop()
        }
        if !phase.isActive { pendingApprovals.removeAll() }
    }

    /// The user pressed stop.
    public mutating func stop() {
        guard phase.isActive else { return }
        finishSteps()
        pendingApprovals.removeAll()
        phase = .stopped
    }

    private mutating func finishSteps() {
        for index in steps.indices where steps[index].state == .running {
            steps[index].state = .done
        }
    }
}
