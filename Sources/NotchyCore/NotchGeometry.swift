import CoreGraphics

/// Where the notch is on a screen and the rectangles derived from it.
///
/// All rectangles are in AppKit global screen coordinates (origin bottom-left, y up),
/// the same space as `NSEvent.mouseLocation` and `NSWindow.frame`.
public struct NotchGeometry: Equatable, Sendable {
    /// Width used to draw a notch on displays that have none (external monitors, older Macs).
    public static let fallbackNotchWidth: CGFloat = 190
    /// Height used for that drawn notch when the menu bar height is unknown (auto-hidden).
    public static let fallbackNotchHeight: CGFloat = 24

    /// Room around the notch shape for its flared top corners and for springy animations that
    /// briefly overshoot the final size.
    public static let edgePadding: CGFloat = 32
    /// How far outside the closed notch the pointer may be and still count as hovering it.
    public static let hoverSlop: CGFloat = 8
    /// How far outside the open notch the pointer may stray before it closes.
    public static let leaveSlop: CGFloat = 12

    public let screenFrame: CGRect
    /// The camera housing (or the notch NOTCHY draws in its place).
    public let closedSize: CGSize
    /// `false` when the screen has no camera housing and the notch is drawn by NOTCHY.
    public let hasPhysicalNotch: Bool

    /// - Parameters:
    ///   - safeAreaTop: `NSScreen.safeAreaInsets.top`; greater than zero only on notched screens.
    ///   - auxiliaryTopLeftWidth: width of `NSScreen.auxiliaryTopLeftArea`, if any.
    ///   - auxiliaryTopRightWidth: width of `NSScreen.auxiliaryTopRightArea`, if any.
    ///   - menuBarHeight: height of the menu bar on this screen, 0 if unknown or hidden.
    public init(
        screenFrame: CGRect,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftWidth: CGFloat?,
        auxiliaryTopRightWidth: CGFloat?,
        menuBarHeight: CGFloat
    ) {
        self.screenFrame = screenFrame

        if safeAreaTop > 0, let left = auxiliaryTopLeftWidth, let right = auxiliaryTopRightWidth,
           screenFrame.width - left - right > 0 {
            closedSize = CGSize(width: screenFrame.width - left - right, height: safeAreaTop)
            hasPhysicalNotch = true
        } else {
            let height = menuBarHeight > 0 ? menuBarHeight : Self.fallbackNotchHeight
            closedSize = CGSize(width: Self.fallbackNotchWidth, height: height)
            hasPhysicalNotch = false
        }
    }

    /// The closed notch, flush with the top edge of the screen.
    public var closedRect: CGRect { shapeRect(closedSize) }

    /// A notch shape of `size`, flush with the top edge of the screen and centred on the notch.
    public func shapeRect(_ size: CGSize) -> CGRect {
        CGRect(
            x: screenFrame.midX - size.width / 2,
            y: screenFrame.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }

    /// The window for a notch shape of `size`: the shape plus `edgePadding`. The window is kept
    /// this tight so it never blocks clicks meant for the apps underneath.
    public func panelFrame(for size: CGSize) -> CGRect {
        shapeRect(CGSize(
            width: size.width + Self.edgePadding * 2,
            height: size.height + Self.edgePadding
        ))
    }

    /// Whether the notch should be open with the pointer at `pointer`.
    ///
    /// - Parameter shapeSize: the size of the notch as currently drawn. Closed, that is the
    ///   camera housing or the wider preview shown while an agent works; open, the open notch.
    ///   Open uses a more forgiving zone, so the notch does not flicker at its edge.
    public func wantsOpen(pointer: CGPoint, isOpen: Bool, shapeSize: CGSize) -> Bool {
        let shape = shapeRect(shapeSize)
        // Closed, the zone reaches a little above the screen so a pointer pinned to the very top
        // edge (y == maxY, which `CGRect.contains` excludes) still counts.
        let zone = isOpen
            ? shape.insetBy(dx: -Self.leaveSlop, dy: -Self.leaveSlop)
            : shape.insetBy(dx: -Self.hoverSlop, dy: -Self.hoverSlop / 2)
        return zone.contains(pointer)
    }
}
