import CoreGraphics

/// Where the side dock is on a screen and the rectangles derived from it: a small tab flush with
/// the left or right edge, vertically centred, that opens into a tall panel.
///
/// All rectangles are in AppKit global screen coordinates (origin bottom-left, y up),
/// the same space as `NSEvent.mouseLocation` and `NSWindow.frame`.
public struct SideDockGeometry: Equatable, Sendable {
    /// The edge of the screen the dock is on.
    public enum Side: String, CaseIterable, Sendable {
        case left, right
        public var other: Side { self == .left ? .right : .left }
    }

    /// The closed tab.
    public static let tabSize = CGSize(width: 30, height: 64)
    /// How much the closed tab grows while the pointer is on it.
    public static let hoverSwell = CGSize(width: 8, height: 12)
    public static let openWidth: CGFloat = 356
    public static let maximumOpenHeight: CGFloat = 640

    /// Room around the open dock for its flared corners and for springy animations that briefly
    /// overshoot the final size.
    public static let edgePadding: CGFloat = 40
    /// How far outside the closed tab the pointer may be and still count as hovering it. Small,
    /// because the tab sits where the scroll bars of the apps underneath are.
    public static let hoverSlop: CGFloat = 4
    /// How far outside the open dock the pointer may stray before it closes.
    public static let leaveSlop: CGFloat = 14
    /// How far into the screen the tab has to be dragged to open it.
    public static let pullDistance: CGFloat = 64

    /// Space kept free above and below the open dock on short screens.
    private static let verticalMargin: CGFloat = 24
    /// How far past the screen's edge the pointer still counts. Just enough for one pinned to the
    /// edge, since a second display may start right there.
    private static let pastEdgeReach: CGFloat = 2

    /// The usable part of the screen.
    public let area: CGRect
    public let side: Side

    public init(area: CGRect, side: Side = .right) {
        self.area = area
        self.side = side
    }

    /// The open dock, shortened or narrowed to fit a small screen but never smaller than the tab.
    public var openSize: CGSize {
        CGSize(
            width: max(Self.tabSize.width, min(Self.openWidth, area.width)),
            height: max(Self.tabSize.height, min(Self.maximumOpenHeight, area.height - Self.verticalMargin * 2))
        )
    }

    /// A dock shape of `size`, flush with its edge of the area and vertically centred.
    public func rect(_ size: CGSize) -> CGRect {
        CGRect(
            x: side == .right ? area.maxX - size.width : area.minX,
            y: area.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    /// The window: the open dock plus `edgePadding` above, below and towards the middle of the
    /// screen. It stops at the screen's edge, so nothing spills onto a display beside this one.
    public var panelFrame: CGRect {
        let open = openSize
        return rect(CGSize(
            width: open.width + Self.edgePadding,
            height: open.height + Self.edgePadding * 2
        ))
    }

    /// Whether the dock should be open with the pointer at `pointer`.
    ///
    /// - Parameter shapeSize: the size of the dock as currently drawn: the tab, swollen or not,
    ///   when closed; the open dock when open. Open uses a more forgiving zone, so the dock does
    ///   not flicker at its edge.
    public func wantsOpen(pointer: CGPoint, isOpen: Bool, shapeSize: CGSize) -> Bool {
        let shape = rect(shapeSize)
        let slop = isOpen ? Self.leaveSlop : Self.hoverSlop
        // The zone reaches a little past the screen's edge so a pointer pinned to it (x == maxX on
        // the right, which `CGRect.contains` excludes) still counts.
        let zone = CGRect(
            x: side == .right ? shape.minX - slop : shape.minX - Self.pastEdgeReach,
            y: shape.minY - slop,
            width: shape.width + slop + Self.pastEdgeReach,
            height: shape.height + slop * 2
        )
        return zone.contains(pointer)
    }

    /// Whether the pointer is close enough to the dock's edge for the closed tab to care.
    public func isNearEdge(_ pointer: CGPoint) -> Bool {
        switch side {
        case .right: pointer.x >= area.maxX - 80 && pointer.x <= area.maxX + 4
        case .left: pointer.x >= area.minX - 4 && pointer.x <= area.minX + 80
        }
    }

    /// How far a drag of the tab has come towards opening the dock, from 0 to 1. Only travel into
    /// the screen counts: the dock is pulled out of its edge.
    public func pullProgress(from start: CGPoint, to pointer: CGPoint) -> CGFloat {
        let travel = side == .right ? start.x - pointer.x : pointer.x - start.x
        return min(1, max(0, travel / Self.pullDistance))
    }
}
