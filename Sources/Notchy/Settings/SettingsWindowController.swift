import AppKit
import SwiftUI

/// The Settings window. NOTCHY has no menu bar or Dock icon, so this is opened from the notch.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let store: AgentStore
    private var window: NSWindow?

    init(store: AgentStore) {
        self.store = store
    }

    func windowWillClose(_ notification: Notification) {
        store.setLiveUpdates(false)
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        if !window.isVisible { window.center() }
        // An accessory app has to bring itself forward for its window to take focus.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // Pick up agents installed or removed since the last look, and keep running state live.
        Task { await store.rescan() }
        store.setLiveUpdates(true)
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 560, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "NOTCHY Settings"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(store: store))
        window.setFrameAutosaveName("NotchySettings")
        window.delegate = self
        return window
    }
}
