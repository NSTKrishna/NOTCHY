import AppKit
import NotchyCore

// When Claude Code starts NOTCHY as its permission-prompt helper, run only that: a small stdio
// MCP server that relays approval requests to the running NOTCHY. No UI, no Dock icon.
if CommandLine.arguments.count >= 3, CommandLine.arguments[1] == ApprovalBridgeHelper.launchFlag {
    let token = ProcessInfo.processInfo.environment[ApprovalBridgeHelper.tokenVariable] ?? ""
    exit(ApprovalBridgeHelper.run(input: .standardInput, output: .standardOutput,
                                  socketPath: CommandLine.arguments[2], token: token))
}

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
