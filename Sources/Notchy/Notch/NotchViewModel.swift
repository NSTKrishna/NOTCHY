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
        /// Every session working now, here and elsewhere (⌥L).
        case live
        /// One session from the Live page, followed as it works.
        case liveSession(String)

        var isLive: Bool {
            switch self {
            case .live, .liveSession: true
            default: false
            }
        }
    }
    var page: Page = .chat
    /// A two-finger swipe in progress: up to 1 while pulling the closed notch open, down to -1
    /// while pushing the open notch shut. The notch stretches with it.
    var pull: CGFloat = 0
    /// Files are being dragged over the open notch.
    var isDropTargeted = false

    /// A picker opened from the header, shown as a card inside the notch.
    enum Dropdown: Equatable { case agent, model, folder, more }
    var dropdown: Dropdown?
    /// Natural height of the open picker card, measured by the view.
    var dropdownHeight: CGFloat = 0

    func toggleDropdown(_ which: Dropdown) {
        withAnimation(NotchMotion.resize) { dropdown = dropdown == which ? nil : which }
        onShapeChange?()
    }

    func closeDropdown() {
        guard dropdown != nil else { return }
        withAnimation(NotchMotion.resize) { dropdown = nil }
        onShapeChange?()
    }
    /// The pointer is on the closed notch but it hasn't opened yet: the notch swells a little,
    /// so it answers the pointer at once.
    var isHovering = false
    /// Natural height of the Live page's list, measured by the view: the page fits it.
    var livePageContentHeight: CGFloat = 0

    /// The Live page is as tall as its list, within the usual page height.
    var livePageHeight: CGFloat {
        min(max(livePageContentHeight, 132), Layout.maximumPageHeight)
    }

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
        static let activityMaximumWidth: CGFloat = 560
        /// The compact indicator: spinner size, word size and the padding of each wing.
        static let compactSpinner: CGFloat = 12
        static let compactTextSize: CGFloat = 12
        static let compactWingPadding: CGFloat = 12
        /// How much the closed notch grows under the pointer.
        static let hoverSwell = CGSize(width: 44, height: 12)
    }

    /// The largest the notch can be drawn. The window is this big, permanently; see
    /// `NotchWindowController` for why it is never resized.
    var maximumShapeSize: CGSize {
        CGSize(width: max(openWidth, Layout.activityMaximumWidth) + Layout.hoverSwell.width + 40,
               height: min(geometry.screenFrame.height * 0.85, 900))
    }

    /// The closed notch as drawn: a touch wider than the camera housing on a real notch, so the
    /// housing's soft edge never shows beside it.
    private var closedDrawSize: CGSize {
        geometry.hasPhysicalNotch
            ? CGSize(width: geometry.closedSize.width + 4, height: geometry.closedSize.height)
            : geometry.closedSize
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
        // Compact: the agent's logo beside the camera on one side, a loader and one word on the
        // other. Sized for the longest word, so it holds still as the state changes.
        let camera = geometry.closedSize.width
        let word = NotchActivity.allStates.map { Self.width($0, size: Layout.compactTextSize, weight: .semibold) }.max() ?? 60
        let wing = Layout.compactWingPadding * 2 + Layout.compactSpinner + 6 + word
        return (camera + wing * 2).rounded(.up)
    }

    /// Text widths already measured: typesetting is slow, and the notch's size is asked for on
    /// every pointer move and every frame of an animation.
    private static var measured: [String: CGFloat] = [:]

    private static func width(_ text: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
        let key = "\(size)|\(weight.rawValue)|\(text)"
        if let width = measured[key] { return width }
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        let width = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        if measured.count > 400 { measured.removeAll(keepingCapacity: true) }
        measured[key] = width
        return width
    }

    /// ⌥A / ⌥B and the header icons: open a page, or go back to the chat if it's already showing.
    func toggle(_ target: Page) {
        withAnimation(NotchMotion.resize) {
            dropdown = nil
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
        guard isOpen else { return closedShapeSize }
        // A swipe up squeezes the open notch a little before it closes.
        let pushed = min(pull, 0) * 26
        let open = openShapeSize
        return CGSize(width: open.width + pushed, height: max(open.height + pushed, geometry.closedSize.height))
    }

    /// The open notch's size, whether or not it is open right now. The open content is laid out
    /// at this size and stays put while the notch opens and closes: only the outline animates,
    /// so no frame of the animation has to lay the conversation out again.
    var openShapeSize: CGSize {
        var size: CGSize
        if page != .chat {
            // History and Folders share one fixed size, so moving between them (or coming back to
            // either) never shrinks the notch and grows it again.
            let pageHeight = page.isLive ? livePageHeight : Layout.maximumPageHeight
            size = CGSize(width: openWidth,
                          height: (headerHeight + Layout.pageTitleHeight + pageHeight + Layout.bottomPadding).rounded(.up))
        } else {
            let transcript = visibleTranscriptHeight
            let height = headerHeight
                + (transcript > 0 ? transcript + Layout.sectionSpacing : 4)
                + composerHeight
                + Layout.bottomPadding
            size = CGSize(width: openWidth, height: height.rounded(.up))
        }
        if dropdown != nil {
            // The notch grows to fit an open picker card, never shrinking below what it showed.
            size.height = max(size.height, (headerHeight + 6 + dropdownHeight + Layout.bottomPadding).rounded(.up))
        }
        size.height = min(size.height, maximumShapeSize.height)
        return size
    }

    private var closedShapeSize: CGSize {
        var size = closedDrawSize
        if previewEnabled {
            // Same height as the closed notch: it only widens, like a compact Dynamic Island.
            size = CGSize(width: activityWidth, height: geometry.closedSize.height)
        }
        if isHovering, settings.hoverSwell {
            // A wider notch grows a little less, so the swell reads the same at any size.
            let scale: CGFloat = previewEnabled ? 0.6 : 1
            size.width += Layout.hoverSwell.width * scale
            size.height += Layout.hoverSwell.height * scale
        }
        // Pulling it open: it stretches down and out, like rubber, before it gives.
        let stretch = max(pull, 0)
        size.width += 36 * stretch
        size.height += 20 * stretch
        return size
    }
}
