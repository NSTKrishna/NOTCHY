import SwiftUI
import NotchyCore

/// Fills the (tightly sized, transparent) panel and draws the notch at its top centre: the camera
/// housing when idle, its compact indicator (logo and loader) while an agent works, the chat when open.
///
/// There is nothing behind the notch: no shadow or backdrop, just the black shape morphing.
struct NotchRootView: View {
    let model: NotchViewModel
    let openSettings: () -> Void
    let dismiss: () -> Void

    /// Corner radii per state: the closed ones match a real notch's gentle curves; open, the top
    /// flares and bottom corners round out like a Dynamic Island.
    private var radii: (top: CGFloat, bottom: CGFloat) {
        if model.isOpen { return (19, 24) }
        return model.isHovering || model.pull > 0 ? (8, 16) : (6, 14)
    }

    var body: some View {
        let size = model.shapeSize
        let silhouette = NotchSilhouette(size: size, topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)
        let open = model.openShapeSize
        let theme = NotchTheme.resolve(agentID: model.chat.agent?.id, settings: model.settings)

        ZStack(alignment: .top) {
            silhouette.fill(.black)

            // Open, the notch takes the theme's colour below the camera band, with its light.
            if theme.hasBody {
                NotchBody(theme: theme, headerHeight: model.headerHeight, size: open)
                    .frame(width: open.width + 48, height: open.height, alignment: .top)
                    .opacity(model.isOpen ? 1 : 0)
                    .animation(NotchMotion.content(opening: model.isOpen), value: model.isOpen)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            // The open notch's content: built once, laid out at the open size, and kept while
            // closed. Opening only reveals it (the outline grows over it) and fades it in as it
            // settles down out of the camera housing; closing fades it first, quickly.
            NotchChatView(model: model, openSettings: openSettings, dismiss: dismiss)
                .frame(width: open.width, height: open.height, alignment: .top)
                .opacity(model.isOpen ? 1 : 0)
                .offset(y: model.isOpen || NotchMotion.isReduced ? 0 : -8)
                .allowsHitTesting(model.isOpen)
                .accessibilityHidden(!model.isOpen)
                .animation(NotchMotion.content(opening: model.isOpen), value: model.isOpen)

            if !model.isOpen, model.showsPreview {
                NotchPreviewView(model: model)
                    .frame(width: size.width)
                    .transition(.notchWings)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(silhouette)
        // Seal the top edge: anti-aliasing can leave a hairline of wallpaper between the shape and
        // the top of the screen.
        .overlay(alignment: .top) {
            Rectangle().fill(.black).frame(width: size.width, height: 1)
        }
        .environment(\.colorScheme, .dark)
        // Colours and type follow the agent the notch is talking to.
        .environment(\.notchTheme, theme)
        .tint(theme.accent)
        .animation(.easeInOut(duration: 0.3), value: model.chat.agent?.id)
    }
}

/// The open notch's body: black across the camera band, so it still meets the hardware, then the
/// theme's colour with its light as soft glows. Drawn once and composited (it never changes while
/// the notch opens or closes; only its opacity and the outline over it do).
struct NotchBody: View {
    let theme: NotchTheme
    let headerHeight: CGFloat
    let size: CGSize

    var body: some View {
        let band = min(0.4, (headerHeight + 6) / max(size.height, 1))
        ZStack {
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: band),
                                   .init(color: theme.body, location: min(1, band + 0.22)),
                                   .init(color: theme.body, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                ZStack {
                    ForEach(Array(glows(width: w, height: h).enumerated()), id: \.offset) { _, glow in
                        Ellipse()
                            .fill(RadialGradient(colors: [glow.color.opacity(glow.strength), glow.color.opacity(0)],
                                                 center: .center, startRadius: 0, endRadius: glow.radius))
                            .frame(width: glow.radius * 2.2, height: glow.radius * 1.4)
                            .position(glow.center)
                    }
                }
                // The light never reaches the camera band.
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .clear, location: band),
                                             .init(color: .black, location: min(1, band + 0.18)), .init(color: .black, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
            }
        }
        .drawingGroup()
    }

    private struct Glow {
        let color: Color
        let center: CGPoint
        let radius: CGFloat
        let strength: Double
    }

    /// Violet high on the left, orchid high on the right, teal low on the right.
    private func glows(width w: CGFloat, height h: CGFloat) -> [Glow] {
        let colors = theme.glow
        guard !colors.isEmpty else { return [] }
        let spots: [(CGFloat, CGFloat, CGFloat, Double)] = [
            (0.16, 0.42, 0.42, 0.34), (0.86, 0.30, 0.30, 0.22), (0.72, 1.02, 0.46, 0.30),
        ]
        return spots.enumerated().map { index, spot in
            Glow(color: colors[index % colors.count], center: CGPoint(x: w * spot.0, y: h * spot.1),
                 radius: w * spot.2, strength: spot.3)
        }
    }
}

extension NotchTheme {
    /// Whether the open notch has a coloured body rather than plain black.
    var hasBody: Bool { !glow.isEmpty || body != .black }
}
