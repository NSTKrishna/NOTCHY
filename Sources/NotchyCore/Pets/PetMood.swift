/// How an agent's pet is feeling: what its animation says about the session it belongs to.
public enum PetMood: Equatable, Sendable, CaseIterable {
    /// Nothing going on: it rests, with a blink or a look around now and then.
    case idle
    case working
    /// The agent needs the user to approve something.
    case waiting
    case happy
    case sad

    public init(_ kind: NotchActivity.Kind) {
        switch kind {
        case .thinking, .reading, .planning, .writing, .terminal, .responding: self = .working
        case .waiting: self = .waiting
        case .success: self = .happy
        case .failed, .limited: self = .sad
        case .stopped: self = .idle
        }
    }

    /// Goes on for as long as the mood lasts; the others play once and settle.
    public var loops: Bool { self == .working || self == .waiting }
}
