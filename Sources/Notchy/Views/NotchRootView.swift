import SwiftUI
import NotchyCore

/// Fills the (tightly sized, transparent) panel and draws the notch at its top centre: the camera
/// housing when idle, its compact indicator (pet and loader) while an agent works, the chat when open.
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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(silhouette)
        // Over the clipped notch rather than in it: the pet and loader can be at work for hours, and
        // a mask as big as the open notch would be composited with every frame of them.
        .overlay(alignment: .top) {
            if !model.isOpen, model.showsPreview {
                NotchPreviewView(model: model)
                    .frame(width: size.width)
                    .transition(.notchWings)
            }
        }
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
