import AppKit

/// A borderless, transparent panel that sits over the menu bar and the camera housing.
///
/// It never activates NOTCHY (so the app you are working in keeps focus), follows you to
/// every Space including full-screen ones, and is skipped by ⌘-Tab and Mission Control.
final class NotchPanel: NSPanel, NSDraggingDestination {
    init(frame: CGRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .notch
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

    /// Handles drags that reach the window itself rather than a view, in case no view under the
    /// pointer claims them.
    weak var dropTarget: DropCatcherView? {
        didSet { registerForDraggedTypes(DropCatcherView.acceptedTypes) }
    }

    func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dropTarget?.draggingEntered(sender) ?? []
    }

    func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        dropTarget?.draggingUpdated(sender) ?? []
    }

    func draggingExited(_ sender: (any NSDraggingInfo)?) {
        dropTarget?.draggingExited(sender)
    }

    func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { dropTarget != nil }

    func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        dropTarget?.performDragOperation(sender) ?? false
    }

    // Allowed to become key without activating the app, for text input in later versions.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

extension NSWindow.Level {
    /// Above the menu bar (`.mainMenu`) and status items, so the notch draws over both.
    static let notch = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
    /// Over the open notch and side dock, for the dialogs opened from them.
    static let overNotch = NSWindow.Level(rawValue: NSWindow.Level.notch.rawValue + 1)
}
