import SwiftUI
import NotchyCore

/// Fills the (tightly sized, transparent) panel and draws the notch at its top centre: the camera
/// housing when idle, a slightly wider preview while the agent works, the chat when open.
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
        if model.showsPreview { return (10, 20) }
        return model.isHovering || model.pull > 0 ? (8, 16) : (6, 14)
    }

    var body: some View {
        let size = model.shapeSize
        let shape = NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)

        ZStack(alignment: .top) {
            shape.fill(.black)

            // The open notch's content is built once and kept, hidden while closed: opening only
            // fades it in, instead of building the whole conversation again on every hover.
            NotchChatView(model: model, openSettings: openSettings, dismiss: dismiss)
                .frame(width: model.openWidth)
                .opacity(model.isOpen ? 1 : 0)
                .scaleEffect(model.isOpen ? 1 : 0.94, anchor: .top)
                .allowsHitTesting(model.isOpen)
                .accessibilityHidden(!model.isOpen)
                .animation(NotchMotion.content(opening: model.isOpen), value: model.isOpen)

            if !model.isOpen, model.showsPreview {
                NotchPreviewView(model: model)
                    .frame(width: size.width)
                    .transition(.notchContent)
            }
        }
        .frame(width: size.width + radii.top * 2, height: size.height, alignment: .top)
        .clipShape(shape)
        // Seal the top edge: anti-aliasing can leave a hairline of wallpaper between the shape and
        // the top of the screen.
        .overlay(alignment: .top) {
            Rectangle().fill(.black).frame(height: 1).padding(.horizontal, radii.top)
        }
        // The closed activity indicator springs to fit its text as the agent moves between tasks.
        .animation(NotchMotion.activity, value: model.isOpen ? 0 : (model.showsPreview ? model.activityWidth : 0))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        // Colours and type follow the agent the notch is talking to.
        .environment(\.notchTheme, NotchTheme.resolve(agentID: model.chat.agent?.id, settings: model.settings))
        .tint(NotchTheme.resolve(agentID: model.chat.agent?.id, settings: model.settings).accent)
        .animation(.easeInOut(duration: 0.3), value: model.chat.agent?.id)
    }
}
