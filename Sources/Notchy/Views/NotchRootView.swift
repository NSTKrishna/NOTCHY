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

    private var radii: (top: CGFloat, bottom: CGFloat) {
        if model.isOpen { return (14, 26) }
        if model.showsPreview { return (10, 22) }
        return model.isHovering ? (8, 13) : (6, 10)
    }

    var body: some View {
        let size = model.shapeSize
        let shape = NotchShape(topCornerRadius: radii.top, bottomCornerRadius: radii.bottom)

        ZStack(alignment: .top) {
            shape.fill(.black)

            if model.isOpen {
                NotchChatView(model: model, openSettings: openSettings, dismiss: dismiss)
                    .frame(width: model.openWidth)
                    .transition(.notchContent)
            } else if model.showsPreview {
                NotchPreviewView(model: model)
                    .frame(width: size.width)
                    .transition(.notchContent)
            }
        }
        .frame(width: size.width + radii.top * 2, height: size.height, alignment: .top)
        .clipShape(shape)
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
