import AppKit
import SwiftUI

/// The Settings window. NOTCHY has no menu bar or Dock icon, so this is opened from the notch.
/// A dark, translucent window whose content runs under the title bar, with the sidebar on the left.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let store: AgentStore
    private let preferences: NotchSettings
    private var window: NSWindow?

    init(store: AgentStore, preferences: NotchSettings) {
        self.store = store
        self.preferences = preferences
    }

    func windowWillClose(_ notification: Notification) {
        store.setLiveUpdates(false)
    }

    func show(page: SettingsPage = .general) {
        let window = self.window ?? makeWindow(page: page)
        self.window = window
        if !window.isVisible { window.center() }
        // An accessory app has to bring itself forward for its window to take focus.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // Pick up agents installed or removed since the last look, and keep running state live.
        Task { await store.rescan() }
        store.setLiveUpdates(true)
    }

    private func makeWindow(page: SettingsPage) -> NSWindow {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 760, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "NOTCHY Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.minSize = CGSize(width: 720, height: 560)

        // Frosted glass behind everything, as in macOS's own utility windows.
        let glass = NSVisualEffectView()
        glass.material = .hudWindow
        glass.blendingMode = .behindWindow
        glass.state = .active
        let hosting = NSHostingView(rootView: SettingsView(store: store, settings: preferences, initialPage: page))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        glass.addSubview(hosting)
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: glass.leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: glass.trailingAnchor),
            hosting.topAnchor.constraint(equalTo: glass.topAnchor),
            hosting.bottomAnchor.constraint(equalTo: glass.bottomAnchor),
        ])
        window.contentView = glass
        window.setFrameAutosaveName("NotchySettingsWindow")
        window.delegate = self
        return window
    }
}
