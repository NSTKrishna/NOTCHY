import CoreGraphics
import Foundation

/// Which AI chat product the captured Chrome tab is showing.
public enum ChromeSite: String, Codable, Sendable {
    case chatgpt
    case claude
    case other
    case unknown

    /// Classifies by exact host match so look-alike hosts (`claude.ai.evil.com`) are not trusted.
    public static func classify(url: String?) -> ChromeSite {
        guard let raw = url?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return .unknown
        }
        // The address bar often omits the scheme ("chatgpt.com/c/…").
        let normalised = raw.contains("://") ? raw : "https://\(raw)"
        guard let host = URLComponents(string: normalised)?.host?.lowercased() else {
            return .unknown
        }
        func matches(_ domain: String) -> Bool { host == domain || host.hasSuffix(".\(domain)") }

        if matches("chatgpt.com") || host == "chat.openai.com" { return .chatgpt }
        if matches("claude.ai") { return .claude }
        return .other
    }
}

/// Everything NOTCHY records about its target at the instant of invocation,
/// before any NOTCHY UI can take focus.
public struct CaptureTargetSnapshot: Codable, Sendable {
    public let pid: pid_t
    public let bundleIdentifier: String?
    public let appName: String?
    public let isFrontmost: Bool
    /// Independent cross-check from the window server: owner of the frontmost normal-layer
    /// on-screen window. Should equal `pid`. (The AX system-wide `AXFocusedApplication` was tried
    /// first but returns `cannotComplete` on macOS 26.6.)
    public let frontWindowOwnerPID: pid_t?
    public let windowTitle: String?
    public let windowFrame: CGRect?
    public let chromeWindowCount: Int
    public let url: String?
    public let urlSource: URLSource
    public let site: ChromeSite
    /// How the captured page was chosen when the window shows several (split view, DevTools).
    public let paneChoice: PaneChoice
    public let otherPaneURLs: [String]
    public let capturedAt: Date

    public enum URLSource: String, Codable, Sendable {
        case webAreaAXURL
        case addressBar
        case none
    }

    public enum PaneChoice: String, Codable, Sendable {
        /// The window shows a single page.
        case onlyPane
        /// Several pages; the one containing keyboard focus was chosen.
        case focusedPane
        /// Several pages and focus is in none of them; the first was taken and must be flagged.
        case ambiguous
        /// No page found.
        case none
    }
}

public enum ExtractionMethod: String, Codable, Sendable {
    case selectedAccessibility
    case windowAccessibility
}

public struct SourceSpan: Identifiable, Codable, Sendable {
    public let id: String
    public let text: String
    public let method: ExtractionMethod
    public let order: Int
    public let role: String
    /// Nearest ARIA landmark subrole (e.g. `AXLandmarkMain`, `AXLandmarkNavigation`), used to
    /// test whether sidebar noise can be filtered without site-specific selectors.
    public let landmark: String?
    /// Screen coordinates, top-left origin (the AX convention).
    public let boundingBox: CGRect?
    /// Whether the span intersects the visible web viewport.
    public let isOnScreen: Bool

    public init(
        id: String,
        text: String,
        method: ExtractionMethod,
        order: Int,
        role: String,
        landmark: String?,
        boundingBox: CGRect?,
        isOnScreen: Bool
    ) {
        self.id = id
        self.text = text
        self.method = method
        self.order = order
        self.role = role
        self.landmark = landmark
        self.boundingBox = boundingBox
        self.isOnScreen = isOnScreen
    }

    /// Copy safe to write to disk: keeps provenance, drops content.
    public var redacted: SourceSpan {
        SourceSpan(
            id: id, text: "[\(text.count) chars redacted]", method: method, order: order,
            role: role, landmark: landmark, boundingBox: boundingBox, isOnScreen: isOnScreen
        )
    }
}

public enum TextNormalizer {
    /// Normalisation used for "exact normalised match" comparisons: unify line endings and
    /// non-breaking spaces, strip trailing whitespace per line, collapse blank-line runs, trim.
    /// Chrome puts U+FFFC (object replacement) where an embedded element such as a button or
    /// icon sits; those mark element boundaries, so they become line breaks.
    /// Returns nil for nil or whitespace-only input so "no selection" is never an empty string.
    public static func normalize(_ text: String?) -> String? {
        guard let text else { return nil }
        let lines = text
            .replacingOccurrences(of: "[ \\t]*\u{FFFC}+[ \\t]*", with: "\n", options: .regularExpression)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .components(separatedBy: "\n")
            .map { line in
                var line = Substring(line)
                while let last = line.last, last == " " || last == "\t" { line.removeLast() }
                return String(line)
            }

        var collapsed: [String] = []
        for line in lines {
            if line.isEmpty, collapsed.last?.isEmpty == true { continue }
            collapsed.append(line)
        }
        let result = collapsed.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? nil : result
    }
}
