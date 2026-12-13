import AppKit

/// A borderless, transparent panel that sits over the menu bar and the camera housing.
///
/// It never activates NOTCHY (so the app you are working in keeps focus), follows you to
/// every Space including full-screen ones, and is skipped by ⌘-Tab and Mission Control.
final class NotchPanel: NSPanel {
    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        // Above the menu bar (.mainMenu) and status items, so the notch draws over both.
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false // SwiftUI draws the shadow so it follows the notch's shape.
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        // Closed, the panel lets every click through to the menu bar under it.
        ignoresMouseEvents = true
    }

    // Allowed to become key without activating the app, for text input in later versions.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
