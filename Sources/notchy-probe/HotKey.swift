import Carbon.HIToolbox

/// System-wide hotkey via Carbon `RegisterEventHotKey`, which needs no Accessibility or
/// Input Monitoring permission and never activates this process — so the frontmost
/// application is still the user's app when the handler runs.
@MainActor
final class HotKey {
    private let action: @MainActor () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private(set) var status: OSStatus = noErr

    init(keyCode: Int, modifiers: Int, action: @escaping @MainActor () -> Void) {
        self.action = action
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        status = InstallEventHandler(
            GetApplicationEventTarget(), hotKeyEventHandler, 1, &eventType, userData, &handlerRef
        )
        guard status == noErr else { return }
        let id = EventHotKeyID(signature: OSType(0x4E54_4348) /* 'NTCH' */, id: 1)
        status = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef
        )
    }

    var isRegistered: Bool { status == noErr && hotKeyRef != nil }

    fileprivate func fire() { action() }
}

private func hotKeyEventHandler(
    _: EventHandlerCallRef?, _: EventRef?, _ userData: UnsafeMutableRawPointer?
) -> OSStatus {
    // Carbon delivers hotkey events on the main thread. Pass the pointer as an integer so it
    // can cross into the main-actor closure.
    let address = UInt(bitPattern: userData)
    guard address != 0 else { return OSStatus(eventNotHandledErr) }
    MainActor.assumeIsolated {
        let pointer = UnsafeMutableRawPointer(bitPattern: address)!
        Unmanaged<HotKey>.fromOpaque(pointer).takeUnretainedValue().fire()
    }
    return noErr
}
