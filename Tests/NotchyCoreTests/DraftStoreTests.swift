import Foundation
import Testing
@testable import NotchyCore

@Test func draftsAreKeptPerConversationAndEmptyOnesForgotten() {
    var store = DraftStore()
    store.save(Draft(text: "Fix the login bug", attachments: ["/p/a.png"]), for: "session-a")
    store.save(Draft(text: "", attachments: []), for: "session-b")
    #expect(store.draft(for: "session-a") == Draft(text: "Fix the login bug", attachments: ["/p/a.png"]))
    #expect(!store.hasDraft(for: "session-b"))
    store.save(Draft(text: "   \n", attachments: []), for: "session-a") // Cleared, e.g. after sending.
    #expect(!store.hasDraft(for: "session-a"))
}

@Test func attachmentsAloneAreADraft() {
    var store = DraftStore()
    store.save(Draft(text: "", attachments: ["/p/shot.png"]), for: DraftStore.newChatKey)
    #expect(store.hasDraft(for: DraftStore.newChatKey))
}

@Test func renamingMovesTheDraftToTheAgentSessionID() {
    var store = DraftStore()
    store.save(Draft(text: "half a thought", attachments: []), for: "conversation-uuid")
    store.rename("conversation-uuid", to: "agent-session-1")
    #expect(!store.hasDraft(for: "conversation-uuid"))
    #expect(store.draft(for: "agent-session-1")?.text == "half a thought")
}

@Test func oldestDraftsAreDroppedPastTheLimit() {
    var store = DraftStore()
    for index in 0...DraftStore.limit { store.save(Draft(text: "d\(index)", attachments: []), for: "k\(index)") }
    #expect(!store.hasDraft(for: "k0"))
    #expect(store.hasDraft(for: "k\(DraftStore.limit)"))
}

@Test func draftsSurviveEncoding() throws {
    var store = DraftStore()
    store.save(Draft(text: "keep me", attachments: ["/x"]), for: "s")
    let decoded = try JSONDecoder().decode(DraftStore.self, from: JSONEncoder().encode(store))
    #expect(decoded == store)
}
