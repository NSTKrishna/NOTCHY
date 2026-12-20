import Carbon.HIToolbox
import Foundation

/// System-wide keyboard shortcuts through Carbon's hot-key API, which needs no Accessibility
/// permission. The page shortcuts are registered only while the notch or side dock is open, so they still
/// type "å" and "∫" everywhere else.
@MainActor
final class HotKeys {
    struct Shortcut: Hashable {
        let keyCode: UInt32
        let modifiers: UInt32

        static let optionA = Shortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(optionKey))
        static let optionB = Shortcut(keyCode: UInt32(kVK_ANSI_B), modifiers: UInt32(optionKey))
        static let optionL = Shortcut(keyCode: UInt32(kVK_ANSI_L), modifiers: UInt32(optionKey))
        /// Voice, from anywhere: ⌃⌥V. (⌃⌥Space is macOS's own "next input source".)
        static let controlOptionV = Shortcut(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(controlKey | optionKey))
    }

    private static var handlers: [UInt32: () -> Void] = [:]
    private static var eventHandler: EventHandlerRef?
    private var registered: [UInt32: EventHotKeyRef] = [:]
    /// Shared by every set of shortcuts, so two sets never hand out the same id.
    private static var nextID: UInt32 = 1
    private let shortcuts: [(Shortcut, () -> Void)]

    init(_ shortcuts: [(Shortcut, () -> Void)]) {
        self.shortcuts = shortcuts
    }

    var isActive: Bool { !registered.isEmpty }

    func activate() {
        guard registered.isEmpty else { return }
        Self.installHandlerIfNeeded()
        for (shortcut, action) in shortcuts {
            let id = Self.nextID
            Self.nextID += 1
            var reference: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x4E544359), id: id) // 'NTCY'
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, hotKeyID,
                                             GetApplicationEventTarget(), 0, &reference)
            // Another app may own the shortcut; NOTCHY then simply goes without it.
            guard status == noErr, let reference else { continue }
            registered[id] = reference
            Self.handlers[id] = action
        }
    }

    func deactivate() {
        for (id, reference) in registered {
            UnregisterEventHotKey(reference)
            Self.handlers[id] = nil
        }
        registered.removeAll()
    }

    private static func installHandlerIfNeeded() {
        guard eventHandler == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr else { return status }
            let id = hotKeyID.id
            // Carbon delivers hot keys on the main thread.
            MainActor.assumeIsolated { HotKeys.handlers[id]?() }
            return noErr
        }, 1, &eventType, nil, &eventHandler)
    }
}
