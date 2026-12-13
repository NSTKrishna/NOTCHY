import AppKit
import Observation
import SwiftUI
import NotchyCore

/// Owns the notch panel: places it on the notched screen, watches the pointer and trackpad, and
/// opens or closes the notch.
///
/// The panel is sized once, to the largest the notch can be, and never resized while it animates:
/// resizing a window mid-animation is what makes a notch stutter. Instead, the panel only takes
/// mouse events while the pointer is over the notch actually drawn; everywhere else, clicks go
/// straight through to the apps underneath.
@MainActor
final class NotchWindowController {
    /// Hover intent: the pointer has to rest on the notch this long before it opens, so
    /// sweeping across the top of the screen does not trigger it.
    /// How long the pointer rests before the notch opens: the user's hover sensitivity.
    private var openDelay: Duration { settings.hoverSensitivity.delay }
    /// Grace period after the pointer leaves, so brushing past the edge does not close it.
    private let closeDelay: Duration = .milliseconds(300)
    /// How far two fingers travel down (in points) to pull the notch open, or up to close it.
    private let swipeDistance: CGFloat = 46

    private let model: NotchViewModel
    private let panel: NotchPanel
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var pendingTransition: Task<Void, Never>?
    private var pendingTarget: Bool?
    private var swipeTravel: CGFloat = 0
    /// After files are attached the notch stays open this long, so the result can be seen even
    /// though the pointer is elsewhere (it was over the file picker).
    private var holdOpenUntil = Date.distantPast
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
        panel = NotchPanel(frame: geometry.panelFrame(for: model.maximumShapeSize))

        var dismiss: () -> Void = {}
        let hosting = NSHostingView(rootView: NotchRootView(
            model: model,
            openSettings: { openSettings() },
            dismiss: { dismiss() }
        ))
        hosting.sizingOptions = [] // The controller sizes the panel; SwiftUI must not.
        panel.contentView = hosting
        dismiss = { [weak self] in self?.setOpen(false) }
        model.onShapeChange = { [weak self] in self?.updateHitTesting() }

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
        // An agent asking permission taps the trackpad (if haptics are on); the closed notch shows it.
        chat.runtime.approvals.onNewRequest = { [weak self] _ in
            guard let self else { return }
            Haptics.play(self.settings)
        }
        chat.onAttached = { [weak self] in
            guard let self else { return }
            Haptics.play(self.settings)
            self.holdOpenUntil = .now.addingTimeInterval(2.5)
            if !self.model.isOpen { self.setOpen(true) }
            // Re-check once the hold is over, in case the pointer has already left.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2.6))
                self?.pointerMoved()
            }
        }
        // The closed preview widens and narrows with a spring of its own.
        chat.onPreviewChange = { change in withAnimation(NotchMotion.preview, change) }
    }

    func start() {
        panel.orderFrontRegardless()
        followDisplayChoice()
        if pinnedOpen { setOpen(true) }
        // Development aid: `NOTCHY_DEMO_CYCLE=1` opens and closes the notch every 1.6 s, to record
        // and inspect the animation without a pointer.
        if ProcessInfo.processInfo.environment["NOTCHY_DEMO_CYCLE"] == "1" {
            Task { @MainActor [weak self] in
                while let self {
                    try? await Task.sleep(for: .milliseconds(1600))
                    self.setOpen(!self.model.isOpen)
                }
            }
        }
        // Development aid: `NOTCHY_DROPDOWN=model|folder` opens that header picker.
        switch ProcessInfo.processInfo.environment["NOTCHY_DROPDOWN"] {
        case "model": Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(3)); self?.model.toggleDropdown(.model) }
        case "folder": Task { @MainActor [weak self] in try? await Task.sleep(for: .seconds(3)); self?.model.toggleDropdown(.folder) }
        default: break
        }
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

        // Two-finger swipes over the notch: down pulls it open, up (over the header) closes it.
        if let globalScroll = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { _ = self?.scrolled(event) }
        }) {
            eventMonitors.append(globalScroll)
        }
        if let localScroll = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] event in
            MainActor.assumeIsolated { _ = self?.scrolled(event) }
            return event
        }) {
            eventMonitors.append(localScroll)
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
        guard model.isOpen, !pinnedOpen, !model.chat.isShowingPicker else { return }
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
    }

    // MARK: - Hover

    private func pointerMoved() {
        updateHitTesting()
        var target = model.geometry.wantsOpen(pointer: NSEvent.mouseLocation, isOpen: model.isOpen,
                                              shapeSize: model.shapeSize)
        // The closed notch swells as soon as the pointer touches it, before it opens.
        let hovering = !model.isOpen && target
        // Dragging something onto the notch always opens it, to be dropped in.
        let dragging = NSEvent.pressedMouseButtons & 1 != 0
        // Opening on hover is optional; without it, the pointer only swells the notch and a click opens it.
        if !model.isOpen, !settings.expandOnHover, !dragging { target = false }
        if hovering != model.isHovering {
            withAnimation(NotchMotion.hover) { model.isHovering = hovering }
            // A tap as the pointer meets the notch: immediate, physical feedback.
            if hovering { Haptics.play(settings) }
        }
        // While the user is typing in the notch, or a menu from it is open, it stays open.
        // So does it while NOTCHY's file picker is up, and briefly after files are attached.
        if model.isOpen, panel.isKeyWindow || menuIsOpen || pinnedOpen || model.chat.isShowingPicker
            || Date.now < holdOpenUntil { target = true }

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
            model.pull = 0
        }
        swipeTravel = 0
        updateHitTesting()
        if open {
            if settings.pageShortcuts { hotKeys?.activate() }
        } else {
            hotKeys?.deactivate()
            model.page = .chat // Next time it opens on the chat.
            model.dropdown = nil
            model.chat.stashDraft() // Whatever was typed is kept, even across a restart.
        }
        if open {
            model.chat.notchDidOpen()
            // Hover already tapped the trackpad; a click or swipe open gets its own tap.
            if !settings.expandOnHover { Haptics.play(settings) }
        } else if panel.isKeyWindow {
            // Hand the keyboard back to the app the user was in.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    // MARK: - Mouse

    /// Lets the panel take the mouse only over the open notch as drawn; everywhere else (and
    /// whenever the notch is closed) clicks and scrolls pass straight to the apps underneath.
    private func updateHitTesting() {
        let pointer = NSEvent.mouseLocation
        let shape = model.geometry.shapeRect(model.shapeSize).insetBy(dx: -6, dy: -6)
        let interactive = model.isOpen && (shape.contains(pointer) || menuIsOpen)
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    // MARK: - Trackpad

    /// Two-finger swipes on the notch. Down on the closed notch stretches it like rubber and opens
    /// it past a threshold; up on the open notch's header pulls it shut. Momentum is ignored.
    @discardableResult
    private func scrolled(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase == [] else { return false }
        let pointer = NSEvent.mouseLocation
        let geometry = model.geometry
        // Fingers moving down, whatever the scroll-direction setting.
        let down = event.isDirectionInvertedFromDevice ? event.scrollingDeltaY : -event.scrollingDeltaY

        if event.phase == .ended || event.phase == .cancelled {
            swipeTravel = 0
            if model.pull != 0 { withAnimation(NotchMotion.hover) { model.pull = 0 } }
            return false
        }
        if event.phase == .began { swipeTravel = 0 }

        if !model.isOpen {
            guard geometry.wantsOpen(pointer: pointer, isOpen: false, shapeSize: model.shapeSize) else { return false }
            swipeTravel = max(0, swipeTravel + down)
            withAnimation(NotchMotion.hover) { model.pull = min(swipeTravel / swipeDistance, 1) }
            if swipeTravel >= swipeDistance {
                Haptics.play(settings)
                setOpen(true)
            }
            return true
        }

        // Closing only from the header strip, so scrolling the conversation never shuts the notch.
        let header = CGRect(x: geometry.shapeRect(model.shapeSize).minX, y: geometry.screenFrame.maxY - model.headerHeight,
                            width: model.shapeSize.width, height: model.headerHeight + 2)
        guard header.contains(pointer), !pinnedOpen else { return false }
        swipeTravel = min(0, swipeTravel + down)
        withAnimation(NotchMotion.hover) { model.pull = max(swipeTravel / swipeDistance, -1) }
        if -swipeTravel >= swipeDistance {
            Haptics.play(settings)
            setOpen(false)
        }
        return true
    }

    // MARK: - Screens

    private func relayout() {
        setOpen(false)
        model.geometry = Self.currentGeometry(settings.display)
        panel.setFrame(model.geometry.panelFrame(for: model.maximumShapeSize), display: true)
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
