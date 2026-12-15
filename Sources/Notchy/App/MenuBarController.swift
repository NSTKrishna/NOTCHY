import AppKit
import Observation
import SwiftUI

/// NOTCHY's place in the menu bar: a small notch glyph that, clicked, drops down the panel with
/// what's going on, the main switches and every setting, on the system's glass. There is no
/// separate Settings window.
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let popover = NSPopover()
    private let navigation = SettingsNavigation()
    private let store: AgentStore
    private let chat: ChatController
    private let preferences: NotchSettings
    /// The same panel, floating on its own, for when the menu bar (and the icon) is hidden: a
    /// full-screen app, or a menu bar set to hide itself.
    private var floating: NSPanel?
    /// Watches for a click outside the floating panel, to close it as a menu would.
    private var outsideClicks: Any?
    private var escapeKey: Any?
    /// Set by the app delegate: opens the notch, and closes it before the panel shows.
    var openNotch: () -> Void = {}
    var closeNotch: () -> Void = {}

    init(store: AgentStore, preferences: NotchSettings, chat: ChatController) {
        self.store = store
        self.chat = chat
        self.preferences = preferences
        super.init()

        if let button = item.button {
            button.image = MenuBarIcon.image(working: false)
            button.toolTip = "NOTCHY"
            button.target = self
            button.action = #selector(clicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.setAccessibilityLabel("NOTCHY")
        }

        popover.behavior = .transient // Closes on a click anywhere else, like the system's own.
        popover.animates = true
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.delegate = self
        popover.contentSize = MenuBarPanel.size
        popover.contentViewController = NSHostingController(rootView: panel())

        followWorkingState()
    }

    private func panel() -> MenuBarPanel {
        MenuBarPanel(store: store, settings: preferences, chat: chat,
                     openNotch: { [weak self] in
                         self?.dismiss()
                         self?.openNotch()
                     },
                     navigation: navigation)
    }

    /// Opens the panel on a section (from the notch's Settings… or at launch for development).
    func show(page: SettingsPage? = nil) {
        if let page { navigation.page = page }
        closeNotch()
        // An accessory app has to bring itself forward for the panel to take typing.
        NSApp.activate()
        if let button = item.button, button.window?.occlusionState.contains(.visible) == true {
            if !popover.isShown { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
            popover.contentViewController?.view.window?.makeKey()
        } else {
            showFloating()
        }
    }

    private func dismiss() {
        popover.performClose(nil)
        closeFloating()
    }

    private func showFloating() {
        let panel = floating ?? makeFloating()
        floating = panel
        let screen = NSScreen.main ?? NSScreen.screens[0]
        // Where the popover would hang: top right, just under the (hidden) menu bar.
        let top = screen.frame.maxY - (NSStatusBar.system.thickness + 6)
        panel.setFrameTopLeftPoint(NSPoint(x: screen.frame.maxX - MenuBarPanel.size.width - 10, y: top))
        panel.makeKeyAndOrderFront(nil)
        // The shadow follows the rounded glass once it has drawn, not the square window.
        DispatchQueue.main.async { panel.invalidateShadow() }
        store.setLiveUpdates(true)
        Task { await store.rescan() }
        // Closes like a menu: a click anywhere else, or Escape. (Not on losing focus: over a
        // full-screen app NOTCHY may never become the active app, so the panel never keeps it.)
        if outsideClicks == nil {
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.closeFloating() }
            }
        }
        if escapeKey == nil {
            escapeKey = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53 else { return event } // Escape
                let handled = MainActor.assumeIsolated { () -> Bool in
                    guard let self, self.floating?.isVisible == true else { return false }
                    self.closeFloating()
                    return true
                }
                return handled ? nil : event
            }
        }
    }

    private func closeFloating() {
        guard let floating, floating.isVisible else { return }
        floating.orderOut(nil)
        store.setLiveUpdates(false)
        [outsideClicks, escapeKey].compactMap { $0 }.forEach(NSEvent.removeMonitor)
        outsideClicks = nil
        escapeKey = nil
    }

    private func makeFloating() -> NSPanel {
        let panel = FloatingGlassPanel(contentRect: NSRect(origin: .zero, size: MenuBarPanel.size),
                                       styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
                                       backing: .buffered, defer: false)
        // Non-activating, like the notch itself: the only kind of window macOS lets float over
        // another app's full-screen space. It still takes typing when clicked (`canBecomeKey`).
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        let glass = NSGlassEffectView()
        glass.cornerRadius = 22
        glass.contentView = NSHostingView(rootView: self.panel())
        panel.contentView = glass
        return panel
    }


    @objc private func clicked() {
        if popover.isShown { popover.performClose(nil) } else { show() }
    }
}

/// A borderless panel that can still take typing (for the theme's colour field and the like).
private final class FloatingGlassPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

extension MenuBarController {

    func popoverWillShow(_ notification: Notification) {
        item.button?.highlight(true)
        // Pick up agents installed or removed since the last look, and keep running state live.
        Task { await store.rescan() }
        store.setLiveUpdates(true)
    }

    func popoverDidClose(_ notification: Notification) {
        item.button?.highlight(false)
        store.setLiveUpdates(false)
    }

    /// The glyph fills in while an agent is working anywhere.
    private func followWorkingState() {
        let working = withObservationTracking { chat.workingCount > 0 } onChange: { [weak self] in
            Task { @MainActor in self?.followWorkingState() }
        }
        item.button?.image = MenuBarIcon.image(working: working)
    }
}

/// The menu bar glyph: a screen's top edge with the notch in it, drawn as a template so it takes
/// the menu bar's own colour. While an agent works, the notch is filled.
@MainActor
enum MenuBarIcon {
    private static var cache: [Bool: NSImage] = [:]

    static func image(working: Bool) -> NSImage {
        if let image = cache[working] { return image }
        let size = NSSize(width: 18, height: 14)
        let image = NSImage(size: size, flipped: true) { _ in
            NSColor.black.set()
            // The screen.
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 2, width: 15, height: 10.5), xRadius: 2.6, yRadius: 2.6)
            screen.lineWidth = 1.4
            screen.stroke()
            // The notch, hanging from the top edge.
            let notch = NSBezierPath(roundedRect: NSRect(x: 6, y: 1.3, width: 6, height: 3.4), xRadius: 1.3, yRadius: 1.3)
            notch.fill()
            if working {
                // Working: the screen lights up below the notch.
                NSBezierPath(roundedRect: NSRect(x: 4, y: 6.2, width: 10, height: 1.6), xRadius: 0.8, yRadius: 0.8).fill()
                NSBezierPath(roundedRect: NSRect(x: 4, y: 9, width: 6.5, height: 1.6), xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = working ? "NOTCHY, an agent is working" : "NOTCHY"
        cache[working] = image
        return image
    }
}
