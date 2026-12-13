import SwiftUI

/// How the notch moves. Every size change is driven by one of these springs, set explicitly by
/// whoever makes the change, so the shape and its content always move together. The feel follows
/// the user's Motion setting (smooth, snappy or reduced).
@MainActor
enum NotchMotion {
    /// Set from `NotchSettings.motionStyle`.
    static var style: NotchSettings.MotionStyle = .smooth

    /// Opening: a glide out of the camera housing.
    static var open: Animation {
        switch style {
        case .smooth: .smooth(duration: 0.5)
        case .snappy: .spring(response: 0.36, dampingFraction: 0.8)
        case .reduced: .easeOut(duration: 0.18)
        }
    }

    /// Closing: a little quicker than opening.
    static var close: Animation {
        switch style {
        case .smooth: .smooth(duration: 0.36)
        case .snappy: .spring(response: 0.28, dampingFraction: 0.9)
        case .reduced: .easeIn(duration: 0.14)
        }
    }

    /// The swell under the pointer: soft, with just enough give to feel like a response to touch.
    static var hover: Animation {
        switch style {
        case .smooth: .spring(response: 0.34, dampingFraction: 0.78)
        case .snappy: .spring(response: 0.24, dampingFraction: 0.62)
        case .reduced: .easeOut(duration: 0.12)
        }
    }

    /// Content-driven changes (a reply growing, switching pages).
    static var resize: Animation {
        style == .reduced ? .easeInOut(duration: 0.15) : .smooth(duration: style == .snappy ? 0.24 : 0.32)
    }

    /// The closed preview appearing or going away.
    static var preview: Animation {
        style == .reduced ? .easeInOut(duration: 0.15) : .smooth(duration: style == .snappy ? 0.3 : 0.42)
    }

    /// The activity indicator resizing to new text: a gentle overshoot, like the Dynamic Island.
    static var activity: Animation {
        switch style {
        case .smooth: .spring(response: 0.5, dampingFraction: 0.74)
        case .snappy: .spring(response: 0.36, dampingFraction: 0.62)
        case .reduced: .easeInOut(duration: 0.15)
        }
    }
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
