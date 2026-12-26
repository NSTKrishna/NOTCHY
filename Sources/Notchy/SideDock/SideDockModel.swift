import AppKit
import Observation
import SwiftUI
import NotchyCore

/// State of the side dock: the small tab on an edge of the screen, with the pet of the
/// agent in use, that pulls out into everything that isn't the chat itself (past chats, folders,
/// live sessions, the agent and its model).
///
/// The chat lives in the notch at the top. The two share one `ChatController`: what's chosen here
/// opens up there (`openChat`).
@MainActor
@Observable
final class SideDockModel {
    /// What the open dock lists.
    enum Page: Equatable {
        /// Sessions working now, then the agent's past ones by day.
        case chats
        /// The folders the agent has worked in, each with its chats.
        case folders
        /// One of the sessions working now, followed as it goes.
        case liveSession(String)
    }

    /// A picker opened from the dock's header, shown as a card over the list.
    enum Picker: Equatable { case agent, model }

    var geometry: SideDockGeometry
    var isOpen = false
    /// The pointer is on the closed tab: it swells a little, so it answers at once.
    var isHovering = false
    /// The tab being dragged out: 0 at rest, 1 far enough to open.
    var pull: CGFloat = 0
    private(set) var page: Page = .chats
    private(set) var picker: Picker?
    /// What is typed in the search field, over the list being shown.
    var query = ""
    /// The rows unfolded in the lists (a folder, a stack of alike chats), by their ids. Kept while the
    /// dock is closed, so it opens as it was left.
    private(set) var unfolded: Set<String> = []

    let chat: ChatController
    let settings: NotchSettings
    /// Set by the app delegate: opens the notch on the chat.
    @ObservationIgnored var onOpenChat: (() -> Void)?
    /// Set by the dock's controller: puts the dock away.
    @ObservationIgnored var onDismiss: (() -> Void)?
    /// Set by the dock's controller: moves the dock to the other edge of the screen.
    @ObservationIgnored var onSwitchSide: (() -> Void)?

    init(geometry: SideDockGeometry, chat: ChatController, settings: NotchSettings) {
        self.geometry = geometry
        self.chat = chat
        self.settings = settings
        unfolded = [Self.folderRow(chat.projectFolder.path)]
    }

    /// The size the dock is drawn at right now.
    var shapeSize: CGSize { isOpen ? geometry.openSize : closedSize }

    /// The closed tab's size, whether or not the dock is open right now: its logo is laid out in
    /// this, so it stays at the edge while the dock opens and closes around it.
    var closedSize: CGSize {
        var size = SideDockGeometry.tabSize
        if isHovering, settings.hoverSwell {
            size.width += SideDockGeometry.hoverSwell.width
            size.height += SideDockGeometry.hoverSwell.height
        }
        // Dragged out, it stretches like rubber before it gives.
        size.width += 46 * pull
        size.height += 22 * pull
        return size
    }

    /// Switches the list, closing any open picker.
    func show(_ page: Page) {
        withAnimation(NotchMotion.resize) {
            picker = nil
            if page != self.page { query = "" }
            self.page = page
        }
    }

    /// The row of a folder in Folders, and the one that shows all of its chats.
    static func folderRow(_ path: String) -> String { "folder\n" + path }
    static func allOfFolder(_ path: String) -> String { "all\n" + path }

    func toggle(_ row: String) {
        withAnimation(NotchMotion.resize) {
            if unfolded.remove(row) == nil { unfolded.insert(row) }
        }
    }

    func togglePicker(_ which: Picker) {
        withAnimation(NotchMotion.resize) { picker = picker == which ? nil : which }
    }

    func closePicker() {
        guard picker != nil else { return }
        withAnimation(NotchMotion.resize) { picker = nil }
    }

    /// A chat was chosen (or started) here: the dock goes away and the notch opens on it.
    func openChat() {
        closePicker()
        onDismiss?()
        onOpenChat?()
    }
}
