import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let agents = AgentStore()
    private let preferences = NotchSettings()
    private lazy var chat = ChatController(store: agents)
    private lazy var settings = SettingsWindowController(store: agents, preferences: preferences)
    private var notch: NotchWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = NotchWindowController(chat: chat, settings: preferences) { [weak self] in
            self?.settings.show()
        }
        controller.start()
        notch = controller

        // Development aid: `NOTCHY_SETTINGS=<page>` opens Settings on that page at launch.
        if let name = ProcessInfo.processInfo.environment["NOTCHY_SETTINGS"] {
            settings.show(page: SettingsPage(rawValue: name) ?? .general)
        }

        Task {
            await agents.rescan()
            // Development aid: `NOTCHY_SEND="…"` sends one prompt once agents are found.
            if let prompt = ProcessInfo.processInfo.environment["NOTCHY_SEND"], !prompt.isEmpty {
                chat.draft = prompt
                chat.send()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        notch?.stop()
        chat.stopAll() // Don't leave agent processes running after NOTCHY quits.
    }
}
