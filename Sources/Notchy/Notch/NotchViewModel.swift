import AppKit
import Observation
import SwiftUI
import NotchyCore

/// State shared between the window controller (which decides) and the SwiftUI views (which
/// draw), and the notch's size in each state.
@MainActor
@Observable
final class NotchViewModel {
    var geometry: NotchGeometry
    var isOpen = false

    /// What the open notch shows below its header.
    enum Page: Equatable {
        case chat
        /// The agent's past sessions, optionally only those in one folder.
        case history(folder: String?)
        case folders
    }
    var page: Page = .chat
    /// The pointer is on the closed notch but it hasn't opened yet: the notch swells a little,
    /// so it answers the pointer at once.
    var isHovering = false
    /// Natural height of the conversation, measured by the view.
    var transcriptHeight: CGFloat = 0
    /// Height of the area under the conversation (attachments and the input), measured by the view.
    var composerHeight: CGFloat = Layout.inputHeight
    let chat: ChatController
    let settings: NotchSettings

    init(geometry: NotchGeometry, chat: ChatController, settings: NotchSettings) {
        self.geometry = geometry
        self.chat = chat
        self.settings = settings
    }

    /// The closed notch widens into the activity indicator while the agent works, if the user
    /// wants it to.
    private var previewEnabled: Bool { chat.showsPreview && settings.showActivityWhileClosed }

    enum Layout {
        static let minimumOpenWidth: CGFloat = 620
        static let inputHeight: CGFloat = 46
        static let maximumTranscriptHeight: CGFloat = 360
        static let maximumPageHeight: CGFloat = 340
        /// Room for a page's title row above its list.
        static let pageTitleHeight: CGFloat = 34
        static let horizontalPadding: CGFloat = 14
        /// Space under the input (or a page), matching the side padding plus a little for the
        /// notch's rounded bottom corners, so the bar sits evenly inside the shape.
        static let bottomPadding: CGFloat = 16
        static let sectionSpacing: CGFloat = 10
        /// The closed notch's activity indicator. Its status (pixel grid and label) sits on the
        /// right wing beside the camera housing, the agent's logo on the left; the detail line runs
        /// underneath. `activityHeight` is that line; the wings are as wide as the label needs.
        static let activityHeight: CGFloat = 28
        static let activityWingPadding: CGFloat = 14
        static let activityMinimumWing: CGFloat = 44
        static let activityLinePadding: CGFloat = 24
        static let activityMaximumWidth: CGFloat = 560
        /// How much the closed notch grows under the pointer.
        static let hoverSwell = CGSize(width: 44, height: 12)
    }

    var openWidth: CGFloat {
        max(Layout.minimumOpenWidth, geometry.closedSize.width + 420)
    }

    /// The header runs alongside the camera housing.
    var headerHeight: CGFloat { max(geometry.closedSize.height, 28) }

    var visibleTranscriptHeight: CGFloat {
        guard chat.current?.turns.isEmpty == false else { return 0 }
        return min(transcriptHeight, Layout.maximumTranscriptHeight)
    }

    var showsPreview: Bool { !isOpen && previewEnabled }

    /// Width of the closed notch's activity indicator: wide enough for its text, measured the way
    /// it will be drawn. Rounded to steps so a ticking count doesn't make the notch twitch.
    var activityWidth: CGFloat {
        let camera = geometry.closedSize.width
        guard let turn = chat.latestTurn else { return camera + Layout.activityMinimumWing * 2 }
        let activity = NotchActivity.from(turn)
        // The right wing holds the grid and label; the left mirrors it so the camera stays centred.
        let status = 12 + 7 + Self.width(activity.label, size: 12.5, weight: .semibold)
        let wing = max(Layout.activityMinimumWing, status + Layout.activityWingPadding * 2)
        // Commands tick every second; measure against a long time so the width holds still.
        let meta = activity.kind == .terminal ? "  88m 88s" : activity.meta.map { "  \($0)" } ?? ""
        let line = Self.width(activity.detail + meta, size: 12.5, weight: .medium) + Layout.activityLinePadding * 2
        let needed = max(camera + wing * 2, line)
        let stepped = (needed / 16).rounded(.up) * 16
        return min(stepped, Layout.activityMaximumWidth)
    }

    private static func width(_ text: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// ⌥A / ⌥B and the header icons: open a page, or go back to the chat if it's already showing.
    func toggle(_ target: Page) {
        withAnimation(NotchMotion.resize) {
            page = (page == target) ? .chat : target
        }
        onShapeChange?()
    }

    func showChat() {
        withAnimation(NotchMotion.resize) { page = .chat }
        onShapeChange?()
    }

    /// Set by the window controller: resizes the window at the same moment the notch starts to
    /// change, so the first frames of the animation are never clipped.
    @ObservationIgnored var onShapeChange: (() -> Void)?

    /// The size the notch is drawn at right now.
    var shapeSize: CGSize {
        if isOpen, page != .chat {
            // History and Folders share one fixed size, so moving between them (or coming back to
            // either) never shrinks the notch and grows it again.
            return CGSize(width: openWidth,
                          height: (headerHeight + Layout.pageTitleHeight + Layout.maximumPageHeight
                                   + Layout.bottomPadding).rounded(.up))
        }
        if isOpen {
            let transcript = visibleTranscriptHeight
            let height = headerHeight
                + (transcript > 0 ? transcript + Layout.sectionSpacing : 4)
                + composerHeight
                + Layout.bottomPadding
            return CGSize(width: openWidth, height: height.rounded(.up))
        }
        var size = geometry.closedSize
        if previewEnabled {
            size = CGSize(width: activityWidth,
                          height: geometry.closedSize.height + Layout.activityHeight)
        }
        if isHovering, settings.hoverSwell {
            // A wider notch grows a little less, so the swell reads the same at any size.
            let scale: CGFloat = previewEnabled ? 0.6 : 1
            size.width += Layout.hoverSwell.width * scale
            size.height += Layout.hoverSwell.height * scale
        }
        return size
    }
}
