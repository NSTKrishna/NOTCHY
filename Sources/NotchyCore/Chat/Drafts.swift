import Foundation

/// What the user had typed (and attached) in a conversation but not sent yet.
public struct Draft: Codable, Equatable, Sendable {
    public var text: String
    /// Paths of attached files.
    public var attachments: [String]

    public init(text: String, attachments: [String]) {
        self.text = text
        self.attachments = attachments
    }

    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && attachments.isEmpty
    }
}

/// Unsent drafts, one per conversation, so switching to a new chat (or another session) and
/// coming back finds the prompt where it was left.
///
/// Keys are the agent's own session id once a conversation has one (stable across launches, and
/// the same id the History page uses), otherwise NOTCHY's conversation id; the not-yet-started
/// new chat has its own key.
public struct DraftStore: Codable, Equatable, Sendable {
    public static let newChatKey = "new-chat"
    /// Old drafts beyond this many are dropped, oldest first.
    public static let limit = 50

    private var drafts: [String: Draft] = [:]
    private var order: [String] = []

    public init() {}

    public func draft(for key: String) -> Draft? { drafts[key] }

    public func hasDraft(for key: String) -> Bool { drafts[key] != nil }

    /// Saves (or, for an empty draft, forgets) the draft for `key`.
    public mutating func save(_ draft: Draft, for key: String) {
        order.removeAll { $0 == key }
        guard !draft.isEmpty else {
            drafts[key] = nil
            return
        }
        drafts[key] = draft
        order.append(key)
        while order.count > Self.limit {
            drafts[order.removeFirst()] = nil
        }
    }

    /// Moves a draft to a new key (a conversation that has just been given its agent session id).
    public mutating func rename(_ oldKey: String, to newKey: String) {
        guard oldKey != newKey, let draft = drafts[oldKey] else { return }
        save(Draft(text: "", attachments: []), for: oldKey)
        save(draft, for: newKey)
    }
}
