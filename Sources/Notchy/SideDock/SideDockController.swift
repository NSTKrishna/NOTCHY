import AppKit
import Observation
import SwiftUI
import NotchyCore

/// Owns the side dock's panel on the left or right edge of the screen: shows the tab, and opens it when the
/// pointer rests on it, when it's clicked, or when it's dragged out.
///
/// As with the notch, the panel is sized once and never resized while it animates, and it only takes
/// the mouse while the pointer is over the part actually drawn. Clicks anywhere else on that edge,
/// an app's scroll bar included, go to the app underneath.
@MainActor
final class SideDockController {
    /// A touch slower than the notch: the edge of the screen is passed more often by accident.
    private var openDelay: Duration { settings.hoverSensitivity.delay + .milliseconds(60) }
    private let closeDelay: Duration = .milliseconds(140)

    let model: SideDockModel
    private let settings: NotchSettings
    private let panel: NotchPanel
    private var eventMonitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var pendingTransition: Task<Void, Never>?
    private var pendingTarget: Bool?
    /// Opened from the keyboard: it waits this long for the pointer to arrive before closing.
    private var waitsForPointerUntil = Date.distantPast
    private var menuIsOpen = false
    /// Where the tab was pressed, while it's being dragged out.
    private var pullStart: CGPoint?
    /// When hover last opened it. A press right after that was meant for the tab.
    private var hoverOpenedAt = Date.distantPast
    /// The button is still down from a press that opened the dock (or was meant to).
    private var opensWithPress = false
    /// ⌥A, ⌥B, registered only while the notch or the dock is open (they type characters).
    private var pageKeys: HotKeys?
    private var notchIsOpen = false
    /// Development aid: `NOTCHY_DOCK=chats|folders|live|live-detail|agent|model` keeps the dock
    /// open on that list (or with that picker), to inspect it without hovering.
    private let pinned = ProcessInfo.processInfo.environment["NOTCHY_DOCK"]

    init(chat: ChatController, settings: NotchSettings, openSettings: @escaping () -> Void) {
        self.settings = settings
        model = SideDockModel(geometry: Self.currentGeometry(settings), chat: chat, settings: settings)
        panel = NotchPanel(frame: model.geometry.panelFrame)
        // Clicking the dock leaves the keyboard where it was. (Selecting text in it does take it.)
        panel.becomesKeyOnlyIfNeeded = true
        let hosting = NSHostingView(rootView: SideDockRootView(model: model, openSettings: openSettings))
        hosting.sizingOptions = []
        panel.contentView = hosting
        model.onDismiss = { [weak self] in self?.setOpen(false) }
        model.onSwitchSide = { [weak self] in self?.switchSide() }
        pageKeys = HotKeys([
            (.optionA, { [weak self] in self?.togglePage(.chats) }),
            (.optionB, { [weak self] in self?.togglePage(.folders) }),
        ])
    }

    func start() {
        panel.orderFrontRegardless()
        followPlacement()
        openPinned()

        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.pointerMoved() }
        }) { eventMonitors.append(global) }
        // Over the dock's own panel: moves, and the press, drag and release that pull the tab out.
        let own: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .leftMouseDragged, .leftMouseUp]
        if let local = NSEvent.addLocalMonitorForEvents(matching: own, handler: { [weak self] event in
            let type = event.type, window = event.windowNumber
            let handled = MainActor.assumeIsolated { self?.handle(type, inWindow: window) ?? false }
            return handled ? nil : event
        }) { eventMonitors.append(local) }

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.relayout() }
        })
        observers.append(center.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.menuIsOpen = true }
        })
        observers.append(center.addObserver(forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.menuIsOpen = false
                self?.pointerMoved()
            }
        })
        // Switching app or desktop puts the dock away; the usable edge can differ there too (the Dock).
        let workspace = NSWorkspace.shared.notificationCenter
        observers.append(workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                               object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            MainActor.assumeIsolated { self?.closeForSwitch() }
        })
        observers.append(workspace.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closeForSwitch()
                self?.relayoutIfMoved()
            }
        })
    }

    func stop() {
        pageKeys?.deactivate()
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        pendingTransition?.cancel()
    }

    var isOpen: Bool { model.isOpen }

    func close() { setOpen(false) }

    /// The notch opened or closed: the page shortcuts work while either is open.
    func notchChanged(isOpen: Bool) {
        notchIsOpen = isOpen
        updatePageKeys()
    }

    private func updatePageKeys() {
        if settings.pageShortcuts, notchIsOpen || model.isOpen { pageKeys?.activate() } else { pageKeys?.deactivate() }
    }

    /// ⌥A, ⌥B: opens the dock on that list, or puts it away if it's already showing it.
    private func togglePage(_ page: SideDockModel.Page) {
        if model.isOpen, model.page == page {
            setOpen(false)
            return
        }
        model.show(page)
        waitsForPointerUntil = .now.addingTimeInterval(6)
        setOpen(true)
        recheck(after: 6.1)
    }

    // MARK: - Hover

    private func pointerMoved() {
        guard pinned == nil else { return }
        // The button came up without the dock hearing of it (the screen locked, a display went away).
        if NSEvent.pressedMouseButtons & 1 == 0 { endPull() }
        let pointer = NSEvent.mouseLocation
        let geometry = model.geometry
        // Runs for every pointer move on screen: closed and far from the edge, there's nothing to do,
        // once the panel has stopped taking the mouse.
        if !model.isOpen, !model.isHovering, pendingTarget == nil, pullStart == nil, panel.ignoresMouseEvents,
           !geometry.isNearEdge(pointer) {
            return
        }
        let shapeSize = model.shapeSize
        updateHitTesting(pointer: pointer, shapeSize: shapeSize)
        guard pullStart == nil else { return }

        let inside = geometry.wantsOpen(pointer: pointer, isOpen: model.isOpen, shapeSize: shapeSize)
        // A button held down somewhere else (a scroll bar, a window, a selection) isn't reaching for the dock.
        let busy = NSEvent.pressedMouseButtons != 0
        var target = inside
        if !model.isOpen {
            let hovering = inside && !busy
            if hovering != model.isHovering {
                withAnimation(NotchMotion.hover) { model.isHovering = hovering }
                if hovering { Haptics.play(settings) }
            }
            // With "Open on Hover" off, it opens with a click or a pull.
            target = hovering && settings.expandOnHover && !model.chat.isShowingPicker
        } else {
            if inside { waitsForPointerUntil = .distantPast }
            if menuIsOpen || model.chat.isShowingPicker || busy || isSearching || Date.now < waitsForPointerUntil { target = true }
        }

        guard target != model.isOpen else {
            cancelPendingTransition()
            return
        }
        guard pendingTarget != target else { return }
        pendingTransition?.cancel()
        pendingTarget = target
        let delay = target ? openDelay : closeDelay
        pendingTransition = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.pendingTransition = nil
            self.pendingTarget = nil
            if target { self.hoverOpenedAt = .now }
            self.setOpen(target)
        }
    }

    /// Something is typed in the search field, and typing still goes there: it stays open without the pointer.
    private var isSearching: Bool { panel.isKeyWindow && !model.query.isEmpty }

    private func recheck(after seconds: Double) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            self?.pointerMoved()
        }
    }

    private func cancelPendingTransition() {
        pendingTransition?.cancel()
        pendingTransition = nil
        pendingTarget = nil
    }

    private func setOpen(_ open: Bool) {
        cancelPendingTransition()
        guard open != model.isOpen, open || pinned == nil else { return }
        pullStart = nil
        withAnimation(open ? NotchMotion.open : NotchMotion.close) {
            model.isOpen = open
            model.isHovering = false
            model.pull = 0
        }
        if open {
            // Once it has opened: reading agents and models mid-animation would cost it frames.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                if let self, self.model.isOpen { self.model.chat.sideDockDidOpen() }
            }
        } else {
            model.closePicker()
            model.query = ""
            waitsForPointerUntil = .distantPast
            opensWithPress = false
            if panel.isKeyWindow {
                // Text was selected in it: hand the keyboard back to the app the user was in.
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }
        updatePageKeys()
        updateHitTesting()
    }

    private func closeForSwitch() {
        endPull()
        guard model.isOpen, !model.chat.isShowingPicker else { return }
        setOpen(false)
    }

    /// Takes the mouse only over the tab or the open dock, as drawn.
    private func updateHitTesting(pointer: CGPoint = NSEvent.mouseLocation, shapeSize: CGSize? = nil) {
        let shape = model.geometry.rect(shapeSize ?? model.shapeSize)
        let interactive = pullStart != nil || shape.insetBy(dx: -2, dy: -2).contains(pointer)
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    // MARK: - Pulling the tab out

    /// Mouse events over the dock's own panel. Closed, a press on the tab starts a pull: dragged far
    /// enough into the screen it opens, let go early it springs back, and a plain click opens it too.
    private func handle(_ type: NSEvent.EventType, inWindow window: Int) -> Bool {
        let pointer = NSEvent.mouseLocation
        switch type {
        case .leftMouseDown:
            guard window == panel.windowNumber else { return false }
            if model.isOpen {
                // Hover opened it just as the tab was pressed: that press isn't for what is under it now.
                let tab = model.geometry.rect(CGSize(width: SideDockGeometry.tabSize.width + SideDockGeometry.hoverSwell.width,
                                                     height: SideDockGeometry.tabSize.height + SideDockGeometry.hoverSwell.height))
                opensWithPress = Date.now.timeIntervalSince(hoverOpenedAt) < 0.45 && tab.contains(pointer)
                return opensWithPress
            }
            guard model.geometry.rect(model.shapeSize).insetBy(dx: -2, dy: -2).contains(pointer) else { return false }
            cancelPendingTransition()
            pullStart = pointer
            return true
        case .leftMouseDragged:
            if opensWithPress { return true }
            guard let start = pullStart else {
                pointerMoved()
                return false
            }
            let progress = model.geometry.pullProgress(from: start, to: pointer)
            withAnimation(NotchMotion.hover) { model.pull = progress }
            if progress >= 1 {
                Haptics.play(settings)
                setOpen(true)
                opensWithPress = true
            }
            return true
        case .leftMouseUp:
            if opensWithPress {
                opensWithPress = false
                // Pulled out past its own width: it waits for the pointer to come back to it.
                if !model.geometry.wantsOpen(pointer: pointer, isOpen: true, shapeSize: model.shapeSize) {
                    waitsForPointerUntil = .now.addingTimeInterval(3)
                    recheck(after: 3.1)
                }
                return true
            }
            guard let start = pullStart else { return false }
            pullStart = nil
            let moved = hypot(pointer.x - start.x, pointer.y - start.y)
            if moved < 4 || model.pull > 0.5 {
                Haptics.play(settings)
                setOpen(true)
            } else {
                withAnimation(NotchMotion.hover) { model.pull = 0 }
                pointerMoved()
            }
            return true
        default:
            pointerMoved()
            return false
        }
    }

    /// Lets go of a tab being dragged out.
    private func endPull() {
        guard pullStart != nil else { return }
        pullStart = nil
        withAnimation(NotchMotion.hover) { model.pull = 0 }
    }

    // MARK: - Screens

    private func relayout() {
        endPull()
        setOpen(false)
        place()
    }

    private func place() {
        model.geometry = Self.currentGeometry(settings)
        panel.setFrame(model.geometry.panelFrame, display: true)
        updateHitTesting()
    }

    /// From the dock's own button: it goes away here and comes out on the other side, so it's plain
    /// where it went, and waits there for the pointer.
    private func switchSide() {
        let side = model.geometry.side.other
        guard pinned == nil else {
            settings.dockSide = side
            place()
            return
        }
        setOpen(false)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(240))
            guard let self else { return }
            self.settings.dockSide = side
            self.place()
            self.waitsForPointerUntil = .now.addingTimeInterval(4)
            self.setOpen(true)
            self.recheck(after: 4.1)
        }
    }

    private func relayoutIfMoved() {
        if Self.currentGeometry(settings) != model.geometry { relayout() }
    }

    /// Follows the display (the notch's) and the side chosen in Settings.
    private func followPlacement() {
        withObservationTracking {
            _ = settings.display
            _ = settings.dockSide
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.relayoutIfMoved()
                self?.followPlacement()
            }
        }
    }

    /// The chosen edge of the notch's screen, inside the Dock if that's where the user keeps it.
    private static func currentGeometry(_ settings: NotchSettings) -> SideDockGeometry {
        let side = settings.dockSide
        guard let screen = NSScreen.forNotch(settings.display) else {
            return SideDockGeometry(area: CGRect(x: 0, y: 0, width: 1440, height: 900), side: side)
        }
        let frame = screen.frame, visible = screen.visibleFrame
        let left = side == .left ? visible.minX : frame.minX
        let right = side == .right ? visible.maxX : frame.maxX
        return SideDockGeometry(area: CGRect(x: left, y: frame.minY, width: right - left, height: frame.height), side: side)
    }

    // MARK: - Development

    private func openPinned() {
        guard let pinned else { return }
        Task { @MainActor [weak self] in
            // Once agents and live sessions have been found.
            try? await Task.sleep(for: .seconds(2.5))
            guard let self else { return }
            switch pinned {
            case "folders": self.model.show(.folders)
            case "live-detail":
                if let first = self.model.chat.live.sessions.first { self.model.show(.liveSession(first.id)) }
            default: break
            }
            self.setOpen(true)
            switch pinned {
            case "agent": self.model.togglePicker(.agent)
            case "model": self.model.togglePicker(.model)
            default: break
            }
        }
    }
}

extension NSScreen {
    /// The screen Perch lives on: the built-in notched display, or the one with the menu bar.
    static func forNotch(_ choice: NotchSettings.DisplayChoice) -> NSScreen? {
        choice == .main ? screens.first : (screens.first { $0.safeAreaInsets.top > 0 } ?? screens.first)
    }
}
