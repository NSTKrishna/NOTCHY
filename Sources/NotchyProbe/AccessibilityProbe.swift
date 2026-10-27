import ApplicationServices
import CoreGraphics
import Foundation

public enum SelectionStrategy: String, Codable, Sendable {
    /// `AXSelectedText` on the focused element.
    case focusedElement
    /// `AXSelectedText` on an ancestor of the focused element.
    case focusedAncestor
    /// `AXSelectedText` on the page's `AXWebArea`.
    case webArea
    /// `AXSelectedTextMarkerRange` → `AXStringForTextMarkerRange` (WebKit/Chromium text markers).
    case textMarkerRange
}

public struct SelectionAttempt: Codable, Sendable {
    public let strategy: SelectionStrategy
    public let detail: String
}

public struct SelectedTextResult: Codable, Sendable {
    /// Normalised selection, or nil when nothing is selected (never unrelated content).
    public let text: String?
    public let strategy: SelectionStrategy?
    public let focusedRole: String?
    public let attempts: [SelectionAttempt]
    public let durationMs: Double
}

public struct WindowTextResult: Codable, Sendable {
    public enum StopReason: String, Codable, Sendable {
        case completed
        case nodeLimit
        case timeLimit
    }

    public let spans: [SourceSpan]
    public let nodesVisited: Int
    public let maxDepthSeen: Int
    /// Number of nodes whose children were skipped because of the depth limit.
    public let nodesPrunedByDepth: Int
    public let stopReason: StopReason
    public let durationMs: Double

    public var onScreenSpans: [SourceSpan] { spans.filter(\.isOnScreen) }
    public var characterCount: Int { spans.reduce(0) { $0 + $1.text.count } }
}

/// One raw text-bearing AX node, before merging into spans.
public struct TextRun: Sendable {
    public let text: String
    public let role: String
    /// Index of the nearest block-level ancestor; runs sharing it belong to one paragraph.
    public let blockID: Int
    public let frame: CGRect?
    public let landmark: String?

    public init(text: String, role: String, blockID: Int, frame: CGRect?, landmark: String?) {
        self.text = text
        self.role = role
        self.blockID = blockID
        self.frame = frame
        self.landmark = landmark
    }
}

public enum SpanAssembler {
    /// Chrome splits a paragraph into several `AXStaticText` nodes around links and inline
    /// formatting. Consecutive static-text runs under the same block are joined back together.
    public static func assemble(_ runs: [TextRun], viewport: CGRect?) -> [SourceSpan] {
        var groups: [[TextRun]] = []
        for run in runs {
            if let previous = groups.last?.last,
               previous.blockID == run.blockID,
               previous.role == kAXStaticTextRole, run.role == kAXStaticTextRole {
                groups[groups.count - 1].append(run)
            } else {
                groups.append([run])
            }
        }

        var spans: [SourceSpan] = []
        for group in groups {
            guard let text = TextNormalizer.normalize(join(group)) else { continue }
            let frames = group.compactMap(\.frame)
            let reliable = frames.filter(isReliable)
            let box = (reliable.isEmpty ? frames : reliable).reduce(CGRect?.none) { $0?.union($1) ?? $1 }
            let onScreen = viewport.map { viewport in reliable.contains { $0.intersects(viewport) } } ?? true
            spans.append(SourceSpan(
                id: "ax-\(spans.count)", text: text, method: .windowAccessibility,
                order: spans.count, role: group[0].role, landmark: group[0].landmark,
                boundingBox: box, isOnScreen: onScreen
            ))
        }
        return spans
    }

    /// Chrome reports nodes scrolled out of an inner scroll container as a 1-pt sliver clamped
    /// to the container's edge, so such frames say nothing about position or visibility.
    static func isReliable(_ frame: CGRect) -> Bool {
        frame.width > 1 && frame.height > 1
    }

    /// Joins runs, inserting a line break where a run starts on a new line with no whitespace at
    /// the junction (e.g. block-styled links in a sidebar). Wrapped inline text always breaks at
    /// whitespace, so it is joined as is.
    static func join(_ group: [TextRun]) -> String {
        var text = ""
        var previous: TextRun?
        for run in group {
            if let previousFrame = previous?.frame, let frame = run.frame,
               isReliable(previousFrame), isReliable(frame),
               frame.minY >= previousFrame.maxY - 1,
               text.last?.isWhitespace == false, run.text.first?.isWhitespace == false {
                text += "\n"
            }
            text += run.text
            previous = run
        }
        return text
    }
}

public struct AccessibilityProbe {
    public struct Limits: Codable, Sendable {
        public var maxNodes: Int
        public var maxDepth: Int
        public var timeLimit: Double

        public static let `default` = Limits(maxNodes: 5_000, maxDepth: 60, timeLimit: 2.0)

        public init(maxNodes: Int, maxDepth: Int, timeLimit: Double) {
            self.maxNodes = maxNodes
            self.maxDepth = maxDepth
            self.timeLimit = timeLimit
        }
    }

    public let limits: Limits

    public init(limits: Limits = .default) {
        self.limits = limits
    }

    /// Whether this process (for a CLI: the terminal app that launched it) has Accessibility access.
    public static func isTrusted(prompt: Bool = false) -> Bool {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": prompt] as CFDictionary)
    }

    // MARK: Selected text

    public func selectedText(pid: pid_t, webArea: AXUIElement?) -> SelectedTextResult {
        let start = ContinuousClock.now
        var attempts: [SelectionAttempt] = []
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)

        let focused = AX.copy(app, kAXFocusedUIElementAttribute)
        let focusedElement = AX.asElement(focused.value)
        let focusedRole = focusedElement.flatMap { AX.string($0, kAXRoleAttribute) }

        func finish(_ text: String?, _ strategy: SelectionStrategy?) -> SelectedTextResult {
            SelectedTextResult(
                text: text, strategy: strategy, focusedRole: focusedRole,
                attempts: attempts, durationMs: start.elapsedMilliseconds
            )
        }

        if focusedElement == nil {
            attempts.append(SelectionAttempt(strategy: .focusedElement, detail: "no focused element: \(focused.error.name)"))
        }

        // 1–2. The focused element, then its ancestors up to the web area.
        var current = focusedElement
        var level = 0
        while let element = current, level <= 12 {
            let strategy: SelectionStrategy = level == 0 ? .focusedElement : .focusedAncestor
            let role = AX.string(element, kAXRoleAttribute) ?? "?"
            let result = AX.copy(element, kAXSelectedTextAttribute)
            if let text = TextNormalizer.normalize(result.value as? String) {
                attempts.append(SelectionAttempt(strategy: strategy, detail: "level \(level) \(role): found"))
                return finish(text, strategy)
            }
            let outcome = result.error == .success ? "empty" : result.error.name
            attempts.append(SelectionAttempt(strategy: strategy, detail: "level \(level) \(role): \(outcome)"))
            if role == "AXWebArea" || role == kAXWindowRole { break }
            current = AX.element(element, kAXParentAttribute)
            level += 1
        }

        // 3. The web area directly (selection may exist while focus is elsewhere).
        if let webArea {
            let result = AX.copy(webArea, kAXSelectedTextAttribute)
            if let text = TextNormalizer.normalize(result.value as? String) {
                attempts.append(SelectionAttempt(strategy: .webArea, detail: "found"))
                return finish(text, .webArea)
            }
            attempts.append(SelectionAttempt(
                strategy: .webArea, detail: result.error == .success ? "empty" : result.error.name
            ))
        }

        // 4. Text-marker ranges, which Chromium exposes even when AXSelectedText is empty.
        for (label, candidate) in [("webArea", webArea), ("focused", focusedElement)] {
            guard let candidate else { continue }
            let range = AX.copy(candidate, "AXSelectedTextMarkerRange")
            guard let rangeValue = range.value else {
                attempts.append(SelectionAttempt(strategy: .textMarkerRange, detail: "\(label) range: \(range.error.name)"))
                continue
            }
            let string = AX.parameterized(candidate, "AXStringForTextMarkerRange", rangeValue)
            if let text = TextNormalizer.normalize(string.value as? String) {
                attempts.append(SelectionAttempt(strategy: .textMarkerRange, detail: "\(label): found"))
                return finish(text, .textMarkerRange)
            }
            let outcome = string.error == .success ? "empty" : string.error.name
            attempts.append(SelectionAttempt(strategy: .textMarkerRange, detail: "\(label) string: \(outcome)"))
        }

        return finish(nil, nil)
    }

    // MARK: Window text

    private static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXValueAttribute,
        kAXChildrenAttribute, kAXPositionAttribute, kAXSizeAttribute,
    ]
    /// Whether an element's text belongs to the surrounding paragraph rather than forming its own
    /// block. Chrome exposes `<strong>`, `<em>`, `<code>`… as `AXGroup` with subroles such as
    /// `AXStrongStyleGroup`, which is what distinguishes them from paragraph groups.
    static func isInline(role: String, subrole: String?) -> Bool {
        role == "AXLink" || subrole?.hasSuffix("StyleGroup") == true
    }
    /// Roles whose `AXValue` already contains their descendants' text.
    private static let leafTextRoles: Set<String> = [
        kAXStaticTextRole as String, kAXTextAreaRole as String, kAXTextFieldRole as String,
    ]

    /// Bounded depth-first pre-order traversal. Pre-order (not breadth-first) is what keeps
    /// spans in document reading order.
    public func windowText(root: AXUIElement, viewport: CGRect?) -> WindowTextResult {
        let start = ContinuousClock.now
        let deadline = start.advanced(by: .milliseconds(Int(limits.timeLimit * 1_000)))

        struct Pending {
            let element: AXUIElement
            let depth: Int
            let blockID: Int
            let landmark: String?
        }

        var stack = [Pending(element: root, depth: 0, blockID: 0, landmark: nil)]
        var runs: [TextRun] = []
        var visited = 0
        var maxDepthSeen = 0
        var pruned = 0
        var stopReason = WindowTextResult.StopReason.completed

        while let node = stack.popLast() {
            if visited >= limits.maxNodes { stopReason = .nodeLimit; break }
            if ContinuousClock.now >= deadline { stopReason = .timeLimit; break }
            let index = visited
            visited += 1
            maxDepthSeen = max(maxDepthSeen, node.depth)

            let values = AX.multiple(node.element, Self.attributes)
            let role = values[0] as? String ?? "?"
            let subrole = values[1] as? String
            let landmark = subrole?.hasPrefix("AXLandmark") == true ? subrole : node.landmark

            if Self.leafTextRoles.contains(role) {
                if let text = values[2] as? String, TextNormalizer.normalize(text) != nil {
                    runs.append(TextRun(
                        text: text, role: role, blockID: node.blockID,
                        frame: AX.frame(position: values[4], size: values[5]), landmark: landmark
                    ))
                }
                continue
            }

            let children = AX.elements(values[3])
            guard !children.isEmpty else { continue }
            guard node.depth < limits.maxDepth else { pruned += 1; continue }
            let childBlock = Self.isInline(role: role, subrole: subrole) ? node.blockID : index
            for child in children.reversed() {
                stack.append(Pending(element: child, depth: node.depth + 1, blockID: childBlock, landmark: landmark))
            }
        }

        return WindowTextResult(
            spans: SpanAssembler.assemble(runs, viewport: viewport),
            nodesVisited: visited,
            maxDepthSeen: maxDepthSeen,
            nodesPrunedByDepth: pruned,
            stopReason: stopReason,
            durationMs: start.elapsedMilliseconds
        )
    }
}

extension ContinuousClock.Instant {
    public var elapsedMilliseconds: Double {
        let elapsed = duration(to: .now)
        return Double(elapsed.components.seconds) * 1_000 + Double(elapsed.components.attoseconds) / 1e15
    }
}
