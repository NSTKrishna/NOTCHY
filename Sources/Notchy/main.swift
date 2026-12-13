import AppKit

// NOTCHY has no Dock icon and no menu bar: it lives entirely in the notch.
// `.accessory` gives that even when the binary is run directly, outside the .app bundle
// (the bundle also sets LSUIElement in its Info.plist).
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) {
        app.run()
    }
}
