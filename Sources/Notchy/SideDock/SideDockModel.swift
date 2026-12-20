import AppKit
import Observation
import SwiftUI
import NotchyCore

/// State of the side dock: the small tab on the right edge of the screen, with the logo of the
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
        /// The agent's past sessions, optionally only those in one folder.
        case history(folder: String?)
        case folders
        /// Every session working now, here and elsewhere.
        case live
        /// One session from the Live list, followed as it works.
        case liveSession(String)

        var isLive: Bool {
            switch self {
            case .live, .liveSession: true
            default: false
            }
        }

        var isHistory: Bool {
            if case .history = self { true } else { false }
        }
    }

    /// A picker opened from the dock's header, shown as a card over the list.
    enum Picker: Equatable { case agent, model }

    var geometry: SideDockGeometry
    var isOpen = false
    /// The pointer is on the closed tab: it swells a little, so it answers at once.
    var isHovering = false
    /// The tab being dragged out: 0 at rest, 1 far enough to open.
    var pull: CGFloat = 0
    private(set) var page: Page = .history(folder: nil)
    private(set) var picker: Picker?

    let chat: ChatController
    let settings: NotchSettings
    /// Set by the app delegate: opens the notch on the chat.
    @ObservationIgnored var onOpenChat: (() -> Void)?
    /// Set by the dock's controller: puts the dock away.
    @ObservationIgnored var onDismiss: (() -> Void)?

    init(geometry: SideDockGeometry, chat: ChatController, settings: NotchSettings) {
        self.geometry = geometry
        self.chat = chat
        self.settings = settings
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
            self.page = page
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
