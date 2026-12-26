import SwiftUI
import NotchyCore

/// The side dock's outline at a given size: flush with one edge of whatever space it's given,
/// vertically centred. Like the notch turned on its side: it flares where it meets the screen's
/// edge and has round corners facing in. Size and corners animate together, so opening changes this
/// one path and nothing else.
struct SideDockSilhouette: Shape {
    var size: CGSize
    var side: SideDockGeometry.Side
    /// The round corners facing into the screen.
    var corner: CGFloat
    /// The curves out to the screen's edge, above and below the dock's own height.
    var flare: CGFloat
    /// Open along the screen's edge, for drawing a line around the dock but not down the screen.
    var isOpenAtEdge = false

    var edge: SideDockSilhouette {
        var line = self
        line.isOpenAtEdge = true
        return line
    }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(size.width, size.height), AnimatablePair(corner, flare)) }
        set {
            size = CGSize(width: newValue.first.first, height: newValue.first.second)
            corner = newValue.second.first
            flare = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let width = max(size.width, 0), height = max(size.height, 0)
        let right = rect.maxX, left = right - width
        let top = rect.midY - height / 2, bottom = rect.midY + height / 2
        let flare = min(max(self.flare, 0), width / 2)
        let corner = min(max(self.corner, 0), width - flare, height / 2)

        var path = Path()
        path.move(to: CGPoint(x: right, y: top - flare))
        path.addQuadCurve(to: CGPoint(x: right - flare, y: top), control: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: left + corner, y: top))
        path.addQuadCurve(to: CGPoint(x: left, y: top + corner), control: CGPoint(x: left, y: top))
        path.addLine(to: CGPoint(x: left, y: bottom - corner))
        path.addQuadCurve(to: CGPoint(x: left + corner, y: bottom), control: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: right - flare, y: bottom))
        path.addQuadCurve(to: CGPoint(x: right, y: bottom + flare), control: CGPoint(x: right, y: bottom))
        if !isOpenAtEdge { path.closeSubpath() }
        // Drawn for the right edge; the left one is its mirror image.
        return side == .right ? path : path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: rect.minX + rect.maxX, ty: 0))
    }
}
