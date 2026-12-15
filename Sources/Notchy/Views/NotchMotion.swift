import SwiftUI

/// How the notch moves. Every size change is driven by one of these springs, set explicitly by
/// whoever makes the change, so the shape and its content always move together. The feel follows
/// the user's Motion setting (smooth, snappy or reduced).
@MainActor
enum NotchMotion {
    /// Set from `NotchSettings.motionStyle`.
    static var style: NotchSettings.MotionStyle = .smooth

    /// Opening: grows out of the camera housing with a small, lively settle.
    static var open: Animation {
        switch style {
        case .smooth: .spring(response: 0.36, dampingFraction: 0.86)
        case .snappy: .spring(response: 0.28, dampingFraction: 0.8)
        case .reduced: .easeOut(duration: 0.16)
        }
    }

    /// Closing: tucks straight back into the housing, quickly and without any bounce.
    static var close: Animation {
        switch style {
        case .smooth: .spring(response: 0.3, dampingFraction: 1.0)
        case .snappy: .spring(response: 0.24, dampingFraction: 1.0)
        case .reduced: .easeIn(duration: 0.12)
        }
    }

    /// The open notch's content fading in (after the shape has started to grow) or out (before
    /// the shape has finished shrinking).
    static func content(opening: Bool) -> Animation {
        if style == .reduced { return .easeInOut(duration: 0.12) }
        return opening ? .easeOut(duration: 0.24).delay(0.05) : .easeOut(duration: 0.1)
    }

    /// Hover, swipes and small reactions: an interactive spring that follows the pointer and
    /// fingers closely and can be retargeted mid-flight without a jolt.
    static var hover: Animation {
        switch style {
        case .smooth: .interactiveSpring(response: 0.38, dampingFraction: 0.8, blendDuration: 0)
        case .snappy: .interactiveSpring(response: 0.28, dampingFraction: 0.72, blendDuration: 0)
        case .reduced: .easeOut(duration: 0.12)
        }
    }

    /// Content-driven changes (a reply growing, switching pages).
    static var resize: Animation {
        switch style {
        case .smooth: .spring(response: 0.36, dampingFraction: 0.9)
        case .snappy: .spring(response: 0.26, dampingFraction: 0.9)
        case .reduced: .easeInOut(duration: 0.15)
        }
    }

    /// The closed preview appearing or going away.
    static var preview: Animation {
        style == .reduced ? .easeInOut(duration: 0.15) : .spring(response: 0.42, dampingFraction: 0.86)
    }

    /// The activity indicator resizing to new text: a gentle overshoot, like the Dynamic Island.
    static var activity: Animation {
        switch style {
        case .smooth: .spring(response: 0.48, dampingFraction: 0.76)
        case .snappy: .spring(response: 0.36, dampingFraction: 0.68)
        case .reduced: .easeInOut(duration: 0.15)
        }
    }
}

extension AnyTransition {
    /// Content arriving in the open notch grows out of the camera housing as it fades in (a scale
    /// from the top, so it reads as coming out of the notch); leaving, it simply fades, quickly,
    /// so the shape can close cleanly. No blur: it costs frames while the shape animates.
    static var notchContent: AnyTransition {
        .asymmetric(
            insertion: .scale(scale: 0.88, anchor: .top)
                .combined(with: .opacity)
                .animation(.smooth(duration: 0.35)),
            removal: .opacity.animation(.easeOut(duration: 0.12))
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
