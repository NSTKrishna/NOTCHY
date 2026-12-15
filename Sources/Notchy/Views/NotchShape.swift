import SwiftUI

/// The notch silhouette: flat top edge flush with the screen, small outward curves where it
/// meets the menu bar (like the camera housing), and rounded bottom corners.
///
/// The top curves sit inside `rect`, so the notch body is `rect.width - 2 * topCornerRadius` wide.
struct NotchShape: Shape {
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topCornerRadius, bottomCornerRadius) }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let top = min(topCornerRadius, rect.width / 4)
        let bottom = min(bottomCornerRadius, (rect.width - 2 * top) / 2, rect.height - top)

        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        // Top-left: curve in from the menu bar to the notch's left wall.
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top, y: rect.minY + top),
            control: CGPoint(x: rect.minX + top, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + top, y: rect.maxY - bottom))
        // Bottom-left.
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + top + bottom, y: rect.maxY),
            control: CGPoint(x: rect.minX + top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top - bottom, y: rect.maxY))
        // Bottom-right.
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - top, y: rect.maxY - bottom),
            control: CGPoint(x: rect.maxX - top, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - top, y: rect.minY + top))
        // Top-right: curve back out to the menu bar.
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY),
            control: CGPoint(x: rect.maxX - top, y: rect.minY)
        )
        path.closeSubpath()
        return path
    }
}

/// The notch's outline at a given size, drawn at the top centre of whatever space it is given.
/// Its size and corners animate together, so opening and closing change this one path and nothing
/// else: the content inside is already laid out at the open size and is only revealed by it.
struct NotchSilhouette: Shape {
    var size: CGSize
    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(size.width, size.height), AnimatablePair(topCornerRadius, bottomCornerRadius)) }
        set {
            size = CGSize(width: newValue.first.first, height: newValue.first.second)
            topCornerRadius = newValue.second.first
            bottomCornerRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        // The top corners flare outward, beyond the notch's own width.
        let frame = CGRect(x: rect.midX - size.width / 2 - topCornerRadius, y: rect.minY,
                           width: size.width + topCornerRadius * 2, height: size.height)
        return NotchShape(topCornerRadius: topCornerRadius, bottomCornerRadius: bottomCornerRadius).path(in: frame)
    }
}
