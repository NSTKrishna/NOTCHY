import AppKit
import ApplicationServices

public enum ChromeDetectionError: Error, CustomStringConvertible {
    case noFrontmostApplication
    case frontmostIsNotChrome(bundleIdentifier: String?, name: String?)
    case chromeNotRunning

    public var description: String {
        switch self {
        case .noFrontmostApplication:
            "No frontmost application."
        case let .frontmostIsNotChrome(bundleIdentifier, name):
            "Frontmost app is \(name ?? "?") (\(bundleIdentifier ?? "no bundle id")), not Chrome. Nothing captured."
        case .chromeNotRunning:
            "Google Chrome is not running."
        }
    }
}

/// Result of asking Chrome to build its web-content accessibility tree.
public struct WebAccessibilityActivation: Codable, Sendable {
    public enum Method: String, Codable, Sendable {
        case manualAccessibility
        case enhancedUserInterface
        /// Neither setter is supported. Chrome 2026 builds the web tree on demand regardless.
        case unsupported
    }

    public let method: Method
    public let manualAccessibilityResult: String
    public let enhancedUserInterfaceResult: String?
}

/// A resolved capture target: the serialisable snapshot plus live AX handles for extraction.
public struct ChromeTarget {
    public let snapshot: CaptureTargetSnapshot
    public let accessibilityTrusted: Bool
    public let activation: WebAccessibilityActivation?
    public let window: AXUIElement?
    public let webArea: AXUIElement?
    /// Frame of the visible page content, used to decide which spans are on screen.
    public let viewport: CGRect?
    /// How many 300 ms waits were needed before the web area appeared.
    public let webAreaRetries: Int
}

public struct ChromeWindowDetector {
    public static let chromeBundleIdentifiers: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.dev",
        "com.google.Chrome.canary",
    ]

    public static func isChrome(bundleIdentifier: String?) -> Bool {
        bundleIdentifier.map(chromeBundleIdentifiers.contains) ?? false
    }

    public init() {}

    /// The production path: snapshot whatever is frontmost *right now*. Call this before NOTCHY
    /// presents any UI, otherwise NOTCHY itself can become the frontmost application.
    /// Refuses (rather than guessing) when the frontmost app is not Chrome.
    public func snapshotFrontmost() throws(ChromeDetectionError) -> ChromeTarget {
        // Read identity first; everything slower comes after.
        let capturedAt = Date()
        guard let app = NSWorkspace.shared.frontmostApplication else {
            throw .noFrontmostApplication
        }
        guard Self.isChrome(bundleIdentifier: app.bundleIdentifier) else {
            throw .frontmostIsNotChrome(bundleIdentifier: app.bundleIdentifier, name: app.localizedName)
        }
        return resolve(app: app, isFrontmost: true, capturedAt: capturedAt)
    }

    /// Diagnostic path: find a running Chrome even when it is not frontmost (e.g. the terminal
    /// running this probe is). Not used for real invocations.
    public func snapshotRunningChrome() throws(ChromeDetectionError) -> ChromeTarget {
        let capturedAt = Date()
        let running = NSWorkspace.shared.runningApplications
        guard let app = running.first(where: { Self.isChrome(bundleIdentifier: $0.bundleIdentifier) }) else {
            throw .chromeNotRunning
        }
        return resolve(app: app, isFrontmost: app.isActive, capturedAt: capturedAt)
    }

    private func resolve(app: NSRunningApplication, isFrontmost: Bool, capturedAt: Date) -> ChromeTarget {
        let pid = app.processIdentifier
        let frontWindowOwnerPID = Self.frontWindowOwnerPID()
        let trusted = AccessibilityProbe.isTrusted()

        func snapshot(
            title: String? = nil, frame: CGRect? = nil, windowCount: Int = 0,
            url: String? = nil, urlSource: CaptureTargetSnapshot.URLSource = .none,
            paneChoice: CaptureTargetSnapshot.PaneChoice = .none, otherPaneURLs: [String] = []
        ) -> CaptureTargetSnapshot {
            CaptureTargetSnapshot(
                pid: pid, bundleIdentifier: app.bundleIdentifier, appName: app.localizedName,
                isFrontmost: isFrontmost, frontWindowOwnerPID: frontWindowOwnerPID,
                windowTitle: title, windowFrame: frame, chromeWindowCount: windowCount,
                url: url, urlSource: urlSource, site: ChromeSite.classify(url: url),
                paneChoice: paneChoice, otherPaneURLs: otherPaneURLs, capturedAt: capturedAt
            )
        }

        guard trusted else {
            return ChromeTarget(
                snapshot: snapshot(), accessibilityTrusted: false, activation: nil,
                window: nil, webArea: nil, viewport: nil, webAreaRetries: 0
            )
        }

        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, 1.0)
        let activation = Self.enableWebAccessibility(appElement)

        // Chrome's bubbles (e.g. "Memory saver") can be the AX focused window, so prefer a
        // standard window. AXWindows only lists windows on the current Space.
        let windows = AX.elements(AX.value(appElement, kAXWindowsAttribute))
        let candidates = [
            AX.element(appElement, kAXFocusedWindowAttribute),
            AX.element(appElement, kAXMainWindowAttribute),
        ].compactMap { $0 } + windows
        let window = candidates.first { AX.string($0, kAXSubroleAttribute) == kAXStandardWindowSubrole }
            ?? candidates.first
        let title = window.flatMap { AX.string($0, kAXTitleAttribute) }
        let frame = window.flatMap(AX.frame)

        var found = window.map(Self.findWebContent) ?? WebContentSearch()
        var retries = 0
        // Right after Chrome launches, or on a first AX query, the web tree can take over a second.
        while let window, found.webAreas.isEmpty, retries < 6 {
            retries += 1
            Thread.sleep(forTimeInterval: 0.3)
            found = Self.findWebContent(in: window)
        }

        let (webArea, paneChoice) = Self.choosePane(found.webAreas, app: appElement)
        let otherPaneURLs = found.webAreas
            .filter { pane in webArea.map { !CFEqual(pane, $0) } ?? true }
            .map { AX.url(AX.value($0, "AXURL")) ?? "<no url>" }

        var url: String?
        var urlSource = CaptureTargetSnapshot.URLSource.none
        if let webArea, let webURL = AX.url(AX.value(webArea, "AXURL")) {
            url = webURL
            urlSource = .webAreaAXURL
        } else if let field = found.addressField, let typed = AX.string(field, kAXValueAttribute), !typed.isEmpty {
            url = typed
            urlSource = .addressBar
        }

        return ChromeTarget(
            snapshot: snapshot(
                title: title, frame: frame, windowCount: windows.count, url: url, urlSource: urlSource,
                paneChoice: paneChoice, otherPaneURLs: otherPaneURLs
            ),
            accessibilityTrusted: true,
            activation: activation,
            window: window,
            webArea: webArea,
            viewport: webArea.flatMap(AX.frame),
            webAreaRetries: retries
        )
    }

    /// Picks the page the user is in when a window shows several (Chrome split view, docked
    /// DevTools): the web area that contains the app's focused element. Taking the first one
    /// found would silently read the unfocused pane.
    static func choosePane(
        _ webAreas: [AXUIElement], app: AXUIElement
    ) -> (AXUIElement?, CaptureTargetSnapshot.PaneChoice) {
        guard webAreas.count > 1 else { return (webAreas.first, webAreas.isEmpty ? .none : .onlyPane) }
        var current = AX.element(app, kAXFocusedUIElementAttribute)
        var levels = 0
        while let element = current, levels < 100 {
            if let pane = webAreas.first(where: { CFEqual($0, element) }) { return (pane, .focusedPane) }
            current = AX.element(element, kAXParentAttribute)
            levels += 1
        }
        // Focus is outside every page (e.g. in the address bar): no reliable way to choose.
        return (webAreas.first, .ambiguous)
    }

    /// Owner of the frontmost on-screen window at the normal window layer. Owner PIDs need no
    /// Screen Recording permission (window titles would).
    static func frontWindowOwnerPID() -> pid_t? {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let windows = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        let front = windows.first { ($0[kCGWindowLayer as String] as? Int) == 0 }
        return front?[kCGWindowOwnerPID as String] as? pid_t
    }

    /// `AXManualAccessibility` (Chromium/Electron) and `AXEnhancedUserInterface` (the VoiceOver
    /// signal, which can disturb window animations) ask Chrome to build its web tree. On Chrome
    /// as of Oct 2026 both are unsupported and the tree is built on demand; kept so older or
    /// other Chromium builds still get the signal.
    static func enableWebAccessibility(_ app: AXUIElement) -> WebAccessibilityActivation {
        let manual = AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        if manual == .success {
            return WebAccessibilityActivation(
                method: .manualAccessibility, manualAccessibilityResult: manual.name,
                enhancedUserInterfaceResult: nil
            )
        }
        let enhanced = AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        return WebAccessibilityActivation(
            method: enhanced == .success ? .enhancedUserInterface : .unsupported,
            manualAccessibilityResult: manual.name,
            enhancedUserInterfaceResult: enhanced.name
        )
    }

    struct WebContentSearch {
        /// Top-level pages in the window: one normally, more with split view or docked DevTools.
        var webAreas: [AXUIElement] = []
        var addressField: AXUIElement?
    }

    /// Breadth-first search of the window for top-level `AXWebArea`s and, as a URL fallback,
    /// the omnibox text field. Does not descend into web content, so iframes are not counted.
    static func findWebContent(in window: AXUIElement) -> WebContentSearch {
        var result = WebContentSearch()
        var firstTextField: AXUIElement?
        var queue: [(element: AXUIElement, depth: Int)] = [(window, 0)]
        var head = 0

        while head < queue.count, head < 1_500 {
            let (element, depth) = queue[head]
            head += 1
            let values = AX.multiple(element, [kAXRoleAttribute, kAXDescriptionAttribute, kAXChildrenAttribute])
            let role = values[0] as? String

            if role == "AXWebArea" {
                result.webAreas.append(element)
                continue
            }
            if role == kAXTextFieldRole {
                if firstTextField == nil { firstTextField = element }
                let description = (values[1] as? String)?.lowercased() ?? ""
                if result.addressField == nil, description.contains("address") {
                    result.addressField = element
                }
            }
            if depth < 30 {
                queue.append(contentsOf: AX.elements(values[2]).map { ($0, depth + 1) })
            }
        }
        if result.addressField == nil { result.addressField = firstTextField }
        return result
    }
}
