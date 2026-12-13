import SwiftUI

/// How the notch moves. Every size change is driven by one of these springs, set explicitly by
/// whoever makes the change, so the shape and its content always move together.
enum NotchMotion {
    /// Opening: grows out of the camera housing with a little overshoot, like the Dynamic Island.
    /// Opening: a smooth, unhurried glide out of the camera housing that settles without a bounce.
    static let open = Animation.smooth(duration: 0.5)
    /// Closing: a little quicker, equally smooth.
    static let close = Animation.smooth(duration: 0.36)
    /// The swell under the pointer: soft, with just enough give to feel like a response to touch.
    static let hover = Animation.spring(response: 0.34, dampingFraction: 0.78)
    /// Content-driven changes (a reply growing, switching pages).
    static let resize = Animation.smooth(duration: 0.32)
    /// The closed preview appearing or going away.
    static let preview = Animation.smooth(duration: 0.42)
    /// The activity indicator resizing to new text: a gentle overshoot, like the Dynamic Island.
    static let activity = Animation.spring(response: 0.5, dampingFraction: 0.74)
}

/// Content arriving in the notch comes into focus as it grows; leaving, it blurs away first.
private struct FocusIn: ViewModifier {
    let blur: CGFloat
    let opacity: Double
    let scale: CGFloat

    func body(content: Content) -> some View {
        content
            .blur(radius: blur)
            .opacity(opacity)
            .scaleEffect(scale, anchor: .top)
    }
}

extension AnyTransition {
    static var notchContent: AnyTransition {
        .asymmetric(
            // A light blur: heavy blurs cost frames while the notch itself is animating.
            insertion: .modifier(active: FocusIn(blur: 6, opacity: 0, scale: 0.97),
                                 identity: FocusIn(blur: 0, opacity: 1, scale: 1))
                .animation(.smooth(duration: 0.34).delay(0.08)),
            removal: .modifier(active: FocusIn(blur: 4, opacity: 0, scale: 0.98),
                               identity: FocusIn(blur: 0, opacity: 1, scale: 1))
                .animation(.easeIn(duration: 0.12))
        )
    }
}

extension AnyTransition {
    /// Switching between the chat and the History / Folders pages: a quick cross-fade with a slight lift.
    static var notchPage: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .offset(y: 6)).animation(.easeOut(duration: 0.22).delay(0.05)),
            removal: .opacity.animation(.easeIn(duration: 0.1))
        )
    }
}
