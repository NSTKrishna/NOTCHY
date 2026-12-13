import AppKit
import Observation
import SwiftUI
import NotchyCore

/// Owns the notch panel: places it on the notched screen, sizes it to what the notch shows,
/// watches the pointer, and opens or closes the notch.
@MainActor
final class NotchWindowController {
    /// Hover intent: the pointer has to rest on the notch this long before it opens, so
    /// sweeping across the top of the screen does not trigger it.
    /// How long the pointer rests before the notch opens: the user's hover sensitivity.
    private var openDelay: Duration { settings.hoverSensitivity.delay }
    /// Grace period after the pointer leaves, so brushing past the edge does not close it.
    private let closeDelay: Duration = .milliseconds(300)
    /// How long a shrinking notch animates before the panel shrinks to match.
    private let shrinkDelay: Duration = .milliseconds(450)

    private let model: NotchViewModel
    private let panel: NotchPanel
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var pendingTransition: Task<Void, Never>?
    private var pendingTarget: Bool?
    private var pendingShrink: Task<Void, Never>?
    private var menuIsOpen = false
    /// ⌥A History, ⌥B Folders: registered only while the notch is open.
    private var hotKeys: HotKeys?
    /// Development aid: `NOTCHY_PIN_OPEN=1` keeps the notch open, to inspect it without hovering.
    private let pinnedOpen = ProcessInfo.processInfo.environment["NOTCHY_PIN_OPEN"] == "1"

    private let settings: NotchSettings

    init(chat: ChatController, settings: NotchSettings, openSettings: @escaping () -> Void) {
        self.settings = settings
        let geometry = Self.currentGeometry(settings.display)
        model = NotchViewModel(geometry: geometry, chat: chat, settings: settings)
        panel = NotchPanel(frame: geometry.panelFrame(for: geometry.closedSize))

        var dismiss: () -> Void = {}
        let hosting = NSHostingView(rootView: NotchRootView(
            model: model,
            openSettings: { openSettings() },
            dismiss: { dismiss() }
        ))
        hosting.sizingOptions = [] // The controller sizes the panel; SwiftUI must not.
        panel.contentView = hosting
        dismiss = { [weak self] in self?.setOpen(false) }
        model.onShapeChange = { [weak self] in self?.resizePanel() }

        let model = self.model
        hotKeys = HotKeys([
            (.optionA, { model.toggle(.history(folder: nil)) }),
            (.optionB, { model.toggle(.folders) }),
        ])

        chat.onReplyEnded = { [weak self] in
            guard let self else { return }
            // Seen as it arrived if the notch was open.
            if self.model.isOpen { self.model.chat.notchDidOpen() }
            if self.settings.hapticOnReply { Haptics.play(self.settings) }
        }
        // The closed preview widens and narrows with a spring of its own.
        chat.onPreviewChange = { change in withAnimation(NotchMotion.preview, change) }
    }

    func start() {
        panel.orderFrontRegardless()
        followShapeSize()
        followDisplayChoice()
        if pinnedOpen { setOpen(true) }
        // Development aid: `NOTCHY_PAGE=history|folders` opens on that page.
        switch ProcessInfo.processInfo.environment["NOTCHY_PAGE"] {
        case "history": model.page = .history(folder: nil)
        case "folders": model.page = .folders
        default: break
        }

        // Global monitors see the pointer while other apps are frontmost (no Accessibility
        // permission is needed for mouse events); the local one sees it over our own panel.
        // Dragged events let a file dragged onto the notch open it, to be dropped in.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }) {
            eventMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.pointerMoved() }
            return event
        }) {
            eventMonitors.append(local)
        }

        // With "Expand on Hover" off, a click on the notch opens it.
        if let clicks = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.notchClicked() }
        }) {
            eventMonitors.append(clicks)
        }

        let center = NotificationCenter.default
        // Displays plugged in or out, resolution or arrangement changed: re-find the notch.
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        })
        // Typing keeps the notch open; once the user clicks elsewhere, it may close again.
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification,
                                            object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        })
        // Switching to another app or desktop puts the notch away rather than carrying it along.
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            // NOTCHY bringing itself forward (Settings, a file picker) doesn't count.
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { self?.closeForSwitch() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeForSwitch() }
        })
        // A menu from the notch can reach outside it; don't close while one is open.
        observers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuIsOpen = true }
        })
        observers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.menuIsOpen = false
                self?.pointerMoved()
            }
        })
    }

    private func closeForSwitch() {
        guard model.isOpen, !pinnedOpen else { return }
        setOpen(false)
    }

    func stop() {
        hotKeys?.deactivate()
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        pendingTransition?.cancel()
        pendingShrink?.cancel()
    }

    // MARK: - Hover

    private func pointerMoved() {
        var target = model.geometry.wantsOpen(pointer: NSEvent.mouseLocation, isOpen: model.isOpen,
                                              shapeSize: model.shapeSize)
        // The closed notch swells as soon as the pointer touches it, before it opens.
        let hovering = !model.isOpen && target
        // Opening on hover is optional; without it, the pointer only swells the notch and a click opens it.
        if !model.isOpen, !settings.expandOnHover { target = false }
        if hovering != model.isHovering {
            withAnimation(NotchMotion.hover) { model.isHovering = hovering }
            resizePanel()
        }
        // While the user is typing in the notch, or a menu from it is open, it stays open.
        if model.isOpen, panel.isKeyWindow || menuIsOpen || pinnedOpen { target = true }

        guard target != model.isOpen else {
            cancelPendingTransition()
            return
        }
        guard pendingTarget != target else { return } // Already on its way there.

        pendingTransition?.cancel()
        pendingTarget = target
        let delay = target ? openDelay : closeDelay
        pendingTransition = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.pendingTransition = nil
            self.pendingTarget = nil
            self.setOpen(target)
        }
    }

    private func notchClicked() {
        guard !model.isOpen, !settings.expandOnHover,
              model.geometry.wantsOpen(pointer: NSEvent.mouseLocation, isOpen: false, shapeSize: model.shapeSize)
        else { return }
        setOpen(true)
    }

    private func cancelPendingTransition() {
        pendingTransition?.cancel()
        pendingTransition = nil
        pendingTarget = nil
    }

    private func setOpen(_ open: Bool) {
        cancelPendingTransition()
        guard open != model.isOpen else { return }
        withAnimation(open ? NotchMotion.open : NotchMotion.close) {
            model.isOpen = open
            model.isHovering = false
        }
        resizePanel() // Grow the window now, not a frame later.
        // Open, the panel takes clicks; closed, clicks fall through to the menu bar.
        panel.ignoresMouseEvents = !open
        if open {
            if settings.pageShortcuts { hotKeys?.activate() }
        } else {
            hotKeys?.deactivate()
            model.page = .chat // Next time it opens on the chat.
        }
        if open {
            model.chat.notchDidOpen()
            Haptics.play(settings)
        } else if panel.isKeyWindow {
            // Hand the keyboard back to the app the user was in.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Size

    /// Keeps the panel the size of the notch it shows, so its empty corners never swallow clicks
    /// meant for the windows underneath. Grows at once; shrinks after the notch has animated.
    private func followShapeSize() {
        withObservationTracking {
            _ = model.shapeSize
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.resizePanel()
                self?.followShapeSize()
            }
        }
        resizePanel()
    }

    private func resizePanel() {
        let target = model.geometry.panelFrame(for: model.shapeSize)
        let current = panel.frame
        pendingShrink?.cancel()
        if target.width >= current.width, target.height >= current.height {
            if target != current { panel.setFrame(target, display: true) }
            return
        }
        // Grow in whichever direction is needed now; give up the rest once the animation ends.
        let union = target.union(current)
        if union != current { panel.setFrame(union, display: true) }
        pendingShrink = Task { [weak self] in
            try? await Task.sleep(for: self?.shrinkDelay ?? .zero)
            guard !Task.isCancelled, let self else { return }
            let latest = self.model.geometry.panelFrame(for: self.model.shapeSize)
            self.panel.setFrame(latest, display: true)
        }
    }

    // MARK: - Screens

    private func relayout() {
        setOpen(false)
        model.geometry = Self.currentGeometry(settings.display)
        panel.setFrame(model.geometry.panelFrame(for: model.shapeSize), display: true)
    }

    /// The notch lives on the built-in notched display when there is one, otherwise on the
    /// primary display (the one with the menu bar), where NOTCHY draws a notch of its own.
    /// Moves the notch when the user picks another display in Settings.
    private func followDisplayChoice() {
        withObservationTracking {
            _ = settings.display
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.relayout()
                self?.followDisplayChoice()
            }
        }
    }

    private static func currentGeometry(_ choice: NotchSettings.DisplayChoice) -> NotchGeometry {
        let screens = NSScreen.screens
        let notched = screens.first(where: { $0.safeAreaInsets.top > 0 })
        // "Main display" is the one with the menu bar; the built-in notched display is the default.
        let preferred = choice == .main ? screens.first : (notched ?? screens.first)
        guard let screen = preferred else {
            // No screen at all (headless); any frame will do until screens change.
            return NotchGeometry(screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                 safeAreaTop: 0, auxiliaryTopLeftWidth: nil,
                                 auxiliaryTopRightWidth: nil, menuBarHeight: 0)
        }
        return NotchGeometry(
            screenFrame: screen.frame,
            safeAreaTop: screen.safeAreaInsets.top,
            auxiliaryTopLeftWidth: screen.auxiliaryTopLeftArea?.width,
            auxiliaryTopRightWidth: screen.auxiliaryTopRightArea?.width,
            menuBarHeight: screen.frame.maxY - screen.visibleFrame.maxY
        )
    }
}
