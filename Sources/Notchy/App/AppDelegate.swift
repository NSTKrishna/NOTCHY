import AppKit
import NotchyCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let agents = AgentStore()
    private let preferences = NotchSettings()
    private let approvals = ApprovalCenter()
    private lazy var runtime = SessionManager(approvals: approvals)
    private lazy var chat = ChatController(store: agents, runtime: runtime)
    private lazy var menuBar = MenuBarController(store: agents, preferences: preferences, chat: chat)
    private var notch: NotchWindowController?
    /// The tab on the right edge of the screen: everything that isn't the chat.
    private var sideDock: SideDockController?
    /// Turns SIGTERM (`kill`, logout, system shutdown) into a normal quit, so agents are stopped and
    /// pending approvals are denied instead of being left running.
    private var terminationSignal: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { NSApp.terminate(nil) }
        source.resume()
        terminationSignal = source

        let controller = NotchWindowController(chat: chat, settings: preferences) { [weak self] in
            self?.menuBar.show()
        }
        notch = controller
        // The side dock: past chats, folders, live sessions, the agent and its model. What's chosen
        // there opens in the notch.
        let dock = SideDockController(chat: chat, settings: preferences) { [weak self] in self?.menuBar.show() }
        dock.model.onOpenChat = { [weak controller] in controller?.openOnChat() }
        controller.onOpenChange = { [weak dock] isOpen in dock?.notchChanged(isOpen: isOpen) }
        controller.isSideDockOpen = { [weak dock] in dock?.isOpen ?? false }
        controller.start()
        dock.start()
        sideDock = dock
        // The menu bar icon: the panel with status, switches and settings. Created now, so the
        // icon is there from launch.
        menuBar.openNotch = { [weak controller] in controller?.openFromMenuBar() }
        menuBar.closeNotch = { [weak controller, weak dock] in
            controller?.close()
            dock?.close()
        }

        // Development aid: `NOTCHY_SETTINGS=1` opens the menu bar panel at launch.
        if ProcessInfo.processInfo.environment["NOTCHY_SETTINGS"] != nil {
            // After the menu bar icon has been placed, as when it's clicked.
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1.5))
                self?.menuBar.show()
            }
        }

        preferences.onFollowOutsideSessionsChange = { [weak self] enabled in self?.chat.followOutsideSessions(enabled) }
        approvals.autoApprove = { [preferences] in preferences.autoApprove }
        preferences.onAutoApproveChange = { [weak self] enabled in if enabled { self?.approvals.allowAllPending() } }

        Task {
            await agents.rescan()
            // Sessions started anywhere (terminal, editor, the agents' apps) show in the notch.
            chat.followOutsideSessions(preferences.followOutsideSessions)
            // Back on the session that was on screen when NOTCHY last quit, not a blank chat.
            await chat.restoreLastSession()
            // Development aid: `NOTCHY_SEND="…"` sends one prompt once agents are found.
            // Development aid: `NOTCHY_ATTACH="/a.png:/b.txt"` attaches files as a drop would.
            if let files = ProcessInfo.processInfo.environment["NOTCHY_ATTACH"], !files.isEmpty {
                chat.attach(files.split(separator: ":").map { URL(fileURLWithPath: String($0)) })
            }
            // Development aid: plays a voice's sample as picking it in the settings does.
            if let voice = ProcessInfo.processInfo.environment["NOTCHY_SAMPLE"], !voice.isEmpty {
                chat.speech.sample(CallVoice(id: voice))
            }
            if let prompt = ProcessInfo.processInfo.environment["NOTCHY_SEND"], !prompt.isEmpty {
                chat.draft = prompt
                chat.send()
                if ProcessInfo.processInfo.environment["NOTCHY_CALL"] != nil { chat.startCall() }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        notch?.stop()
        sideDock?.stop()
        chat.stashDraft()  // Keep whatever was typed for next time.
        approvals.stop()  // Answer anything still waiting (deny), then close the broker.
        chat.stopAll()    // Don't leave agent processes running after NOTCHY quits.
    }
}
