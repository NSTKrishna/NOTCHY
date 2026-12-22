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
    /// The pointer leaving closes the notch almost at once: just long enough to ignore a
    /// one-frame wobble across the edge (the edge itself has a little slop).
    private let closeDelay: Duration = .milliseconds(40)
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
    /// A chat was just chosen in the side dock, at the far edge of the screen: the notch waits open
    /// until this time for the pointer to reach it.
    private var awaitPointerUntil = Date.distantPast
    /// Waiting for that pointer. Someone typing hasn't moved the mouse: with something typed, or
    /// its answer on the way, the notch stays until they click elsewhere or press Escape.
    private var awaitsPointer: Bool {
        guard awaitPointerUntil != .distantPast else { return false }
        return Date.now < awaitPointerUntil
            || (panel.isKeyWindow && (!model.chat.draft.isEmpty || model.chat.isRunning))
    }
    private var menuIsOpen = false
    /// Takes files dragged onto the notch; see `DropCatcherView`.
    private let dropCatcher = DropCatcherView(frame: .zero)
    /// The drag pasteboard's change count when the mouse went down, to tell a drag that carries
    /// something (files, pictures) from one that moves a window or selects text.
    private var dragChangeCount = -1
    private var isMouseDown = false
    /// Files or pictures are being dragged somewhere on screen.
    private var isDraggingContent = false {
        didSet { dropCatcher.isAcceptingDrags = isDraggingContent }
    }
    /// ⌃⌥V, registered all the time: voice from any app, whether or not the notch is open.
    private var voiceHotKey: HotKeys?
    /// Development aid: `NOTCHY_PIN_OPEN=1` keeps the notch open, to inspect it without hovering.
    private let pinnedOpen = ProcessInfo.processInfo.environment["NOTCHY_PIN_OPEN"] == "1"
    /// Development aid: `NOTCHY_DEMO_CYCLE=1` opens and closes the notch on a loop and ignores the
    /// pointer, so the animation can be recorded wherever the mouse happens to be.
    private let demoCycle = ProcessInfo.processInfo.environment["NOTCHY_DEMO_CYCLE"] == "1"

    private let settings: NotchSettings

    var isOpen: Bool { model.isOpen }
    /// Called once the notch has opened (`true`) or closed (`false`).
    var onOpenChange: ((Bool) -> Void)?
    /// Whether the side dock is open: its live lists update at once too, rather than cross-fading.
    var isSideDockOpen: () -> Bool = { false }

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
        // The drop catcher lies over the SwiftUI content, transparent to clicks except mid-drag.
        // (The hosting view must stay the content view: wrapped in another view, it stops redrawing.)
        dropCatcher.frame = hosting.bounds
        dropCatcher.autoresizingMask = [.width, .height]
        hosting.addSubview(dropCatcher)
        panel.dropTarget = dropCatcher
        dismiss = { [weak self] in self?.setOpen(false) }
        dropCatcher.onTargetChange = { [weak self] targeted in self?.dropTargetChanged(targeted) }
        dropCatcher.onDrop = { [weak self] pasteboard in self?.dropped(pasteboard) ?? false }

        let model = self.model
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
        chat.runtime.approvals.onNewQuestion = { [weak self] _ in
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
        // The closed preview springs as it comes and goes. With the notch open, the same updates
        // (a live session's next step, a reply finishing) apply at once: animating them made the
        // open notch cross-fade its whole content on every update.
        chat.onPreviewChange = { [weak self] change in
            if model.isOpen || self?.isSideDockOpen() == true { change() } else { withAnimation(NotchMotion.preview, change) }
        }
    }

    func start() {
        panel.orderFrontRegardless()
        followDisplayChoice()
        if pinnedOpen { setOpen(true) }
        let voiceHotKey = HotKeys([(.controlOptionV, { [weak self] in self?.voiceCommand() })])
        voiceHotKey.activate()
        // Another app may already own the combination; Settings says so.
        model.chat.voiceShortcutTaken = !voiceHotKey.isActive
        self.voiceHotKey = voiceHotKey
        // Development aid: `NOTCHY_DEMO_CYCLE=1` opens and closes the notch every 1.6 s, to record
        // and inspect the animation without a pointer.
        if demoCycle {
            Task { @MainActor [weak self] in
                while let self {
                    try? await Task.sleep(for: .milliseconds(1600))
                    self.setOpen(!self.model.isOpen)
                }
            }
        }

        // Global monitors see the pointer while other apps are frontmost (no Accessibility
        // permission is needed for mouse events); the local one sees it over our own panel.
        // Dragged events let a file dragged onto the notch open it, to be dropped in.
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
            let isDrag = event.type == .leftMouseDragged
            MainActor.assumeIsolated {
                if isDrag { self?.dragMoved() }
                self?.pointerMoved()
            }
        }) {
            eventMonitors.append(global)
        }
        // Where a drag starts and ends, to notice files being dragged from another app.
        if let downs = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp], handler: { [weak self] event in
            let isDown = event.type == .leftMouseDown
            MainActor.assumeIsolated { self?.mouseButtonChanged(down: isDown) }
        }) {
            eventMonitors.append(downs)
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

        // ⌘V while typing in the notch: copied files or a copied picture become attachments; text
        // pastes into the input as usual.
        if let paste = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let isPaste = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
                && event.charactersIgnoringModifiers?.lowercased() == "v"
            let inPanel = event.windowNumber
            let handled = isPaste && MainActor.assumeIsolated {
                guard let self, self.model.isOpen, inPanel == self.panel.windowNumber,
                      self.model.chat.agent != nil else { return false }
                return self.model.chat.attachFromPasteboard()
            }
            return handled ? nil : event
        }) {
            eventMonitors.append(paste)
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
            MainActor.assumeIsolated {
                self?.awaitPointerUntil = .distantPast // They clicked elsewhere: no more waiting.
                self?.pointerMoved()
            }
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
        voiceHotKey?.deactivate()
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        observers.removeAll()
        pendingTransition?.cancel()
    }

    // MARK: - Hover

    private func pointerMoved() {
        if demoCycle { return }
        // A plain move means no button is held: any drag is over, however it ended.
        if isDraggingContent, NSEvent.pressedMouseButtons & 1 == 0 { endDrag() }
        let pointer = NSEvent.mouseLocation
        // This runs for every pointer move anywhere on screen. With the notch closed and the
        // pointer nowhere near it there is nothing to do: return before any work.
        let nearNotch = CGRect(x: panel.frame.minX - 40, y: panel.frame.maxY - 160,
                               width: panel.frame.width + 80, height: 200)
        if !model.isOpen, !model.isHovering, pendingTarget == nil, !isDraggingContent, !nearNotch.contains(pointer) {
            return
        }
        // Worked out once per move: the notch's size (it measures text) is used twice below.
        let shapeSize = model.shapeSize
        updateHitTesting(pointer: pointer, shapeSize: shapeSize)
        var target = model.geometry.wantsOpen(pointer: pointer, isOpen: model.isOpen, shapeSize: shapeSize)
        // The pointer has reached a notch opened from the side dock: from here on, leaving closes it.
        if model.isOpen, target { awaitPointerUntil = .distantPast }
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
        // The pointer leaving closes it, even mid-typing (what was typed is kept). It stays open
        // only while NOTCHY's own file picker or a menu is up, and briefly after files are attached.
        // It also stays open while you're talking to it, and while it waits for the pointer to come
        // over from the side dock.
        if model.isOpen, menuIsOpen || pinnedOpen || model.chat.isShowingPicker || model.chat.voice.isListening
            || Date.now < holdOpenUntil || awaitsPointer { target = true }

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

    /// Opens the notch from the menu bar. It stays open a few seconds even though the pointer
    /// is up at the menu bar icon, then follows the pointer as usual.
    func openFromMenuBar() {
        holdOpenUntil = .now.addingTimeInterval(4)
        setOpen(true)
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.1))
            self?.pointerMoved()
        }
    }

    /// Opens the notch on a chat chosen in the side dock, ready to type in. The pointer is still at
    /// the screen's edge: the notch waits a few seconds for it, then follows it as usual.
    func openOnChat() {
        awaitPointerUntil = .now.addingTimeInterval(6)
        setOpen(true)
        panel.makeKey()
        model.inputFocusRequest += 1
        Task { @MainActor [weak self] in
            // Taking the keyboard selects the whole input: put the cursor after an unsent draft, so
            // typing adds to it rather than replacing it.
            try? await Task.sleep(for: .milliseconds(60))
            guard let self else { return }
            if self.model.isOpen, let editor = self.panel.firstResponder as? NSTextView { editor.moveToEndOfDocument(nil) }
            try? await Task.sleep(for: .seconds(6))
            self.pointerMoved()
        }
    }

    func close() { setOpen(false) }

    /// ⌃⌥V: opens the notch on the chat, wherever the pointer is, and listens; the message is sent
    /// when you stop talking. Pressed again while listening, it sends at once.
    private func voiceCommand() {
        if !model.chat.voice.isListening {
            holdOpenUntil = .now.addingTimeInterval(3)
            setOpen(true)
        } else {
            // Sent: keep it open a moment to see the reply start.
            holdOpenUntil = .now.addingTimeInterval(4)
        }
        model.chat.voiceCommand()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.1))
            self?.pointerMoved()
        }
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
        if !open {
            awaitPointerUntil = .distantPast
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
        onOpenChange?(open)
    }

    // MARK: - Mouse

    /// Lets the panel take the mouse only over the open notch as drawn; everywhere else (and
    /// whenever the notch is closed) clicks and scrolls pass straight to the apps underneath.
    private func updateHitTesting(pointer: CGPoint = NSEvent.mouseLocation, shapeSize: CGSize? = nil) {
        let shape = model.geometry.shapeRect(shapeSize ?? model.shapeSize).insetBy(dx: -6, dy: -6)
        let interactive = model.isOpen && (shape.contains(pointer) || menuIsOpen)
        if panel.ignoresMouseEvents == interactive { panel.ignoresMouseEvents = !interactive }
    }

    // MARK: - Dragging files in

    private func mouseButtonChanged(down: Bool) {
        isMouseDown = down
        if down {
            dragChangeCount = NSPasteboard(name: .drag).changeCount
        } else {
            endDrag()
        }
    }

    /// While the mouse is dragged anywhere on screen: once the drag carries files or pictures and
    /// reaches the notch, the notch opens at once (no hover delay) and takes the drop.
    private func dragMoved() {
        guard isMouseDown else { return }
        let pasteboard = NSPasteboard(name: .drag)
        if !isDraggingContent, pasteboard.changeCount != dragChangeCount,
           pasteboard.types?.contains(where: DropCatcherView.acceptedTypes.contains) == true {
            isDraggingContent = true
        }
        guard isDraggingContent, model.chat.agent != nil else { return }
        let pointer = NSEvent.mouseLocation
        let zone = model.isOpen
            ? model.geometry.shapeRect(model.shapeSize).insetBy(dx: -6, dy: -6)
            : model.geometry.shapeRect(model.shapeSize).insetBy(dx: -60, dy: -30)
        guard zone.contains(pointer) else { return }
        if !model.isOpen {
            setOpen(true)
            Haptics.play(settings)
        }
        updateHitTesting()
    }

    private func endDrag() {
        guard isDraggingContent else { return }
        isDraggingContent = false
        if model.isDropTargeted { dropTargetChanged(false) }
        updateHitTesting()
    }

    private func dropTargetChanged(_ targeted: Bool) {
        guard targeted != model.isDropTargeted else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { model.isDropTargeted = targeted }
    }

    private func dropped(_ pasteboard: NSPasteboard) -> Bool {
        defer { endDrag() }
        guard model.chat.agent != nil else { return false }
        return model.chat.attachDropped(from: pasteboard)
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
