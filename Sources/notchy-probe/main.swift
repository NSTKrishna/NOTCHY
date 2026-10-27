import AppKit
import Carbon.HIToolbox
import Foundation
import NotchyProbe

// MARK: Options

struct Options {
    var delay: Double = 3
    var jsonPath: String?
    var jsonDirectory: String?
    var includeText = false
    var useRunningChrome = false
    var prompt = false
    var generate = false
    var show = 15
    var expectSelectionFile: String?
    var limits = AccessibilityProbe.Limits.default

    init(_ arguments: ArraySlice<String>) {
        var iterator = arguments.makeIterator()
        func next(_ flag: String) -> String {
            guard let value = iterator.next() else { fail("\(flag) needs a value") }
            return value
        }
        func number(_ flag: String) -> Double {
            guard let value = Double(next(flag)) else { fail("\(flag) needs a number") }
            return value
        }
        while let argument = iterator.next() {
            switch argument {
            case "--delay": delay = number(argument)
            case "--json": jsonPath = next(argument)
            case "--json-dir": jsonDirectory = next(argument)
            case "--include-text": includeText = true
            case "--running": useRunningChrome = true
            case "--prompt": prompt = true
            case "--generate": generate = true
            case "--show": show = Int(number(argument))
            case "--expect-selection-file": expectSelectionFile = next(argument)
            case "--max-nodes": limits.maxNodes = Int(number(argument))
            case "--max-depth": limits.maxDepth = Int(number(argument))
            case "--time-limit": limits.timeLimit = number(argument)
            default: fail("unknown option \(argument)")
            }
        }
    }
}

func fail(_ message: String, code: Int32 = 64) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(code)
}

let usage = """
    notchy-probe — NOTCHY Sprint 0 feasibility probe

    USAGE
      notchy-probe check [--prompt]           Permissions, Chrome and on-device model status
      notchy-probe capture [options]          Count down, then capture the frontmost Chrome window
      notchy-probe listen [options]           Capture every time ⌃⌥N is pressed (Ctrl-C to quit)
      notchy-probe model [--generate]         On-device model availability (+ offline test generation)

    CAPTURE / LISTEN OPTIONS
      --delay <s>                  Seconds to switch to Chrome before capture (capture only, default 3)
      --running                    Use a running Chrome even if it is not frontmost (diagnostic only)
      --json <path>                Write the capture report as JSON (capture)
      --json-dir <dir>             Write one JSON report per activation (listen)
      --include-text               Include captured text in JSON (redacted by default)
      --show <n>                   On-screen spans to print (default 15)
      --expect-selection-file <f>  Compare the selection against a file; exit 4 on mismatch
      --max-nodes <n> --max-depth <n> --time-limit <s>   AX traversal limits (5000 / 60 / 2.0)
    """

// MARK: Report

struct CaptureReport: Codable {
    struct Selection: Codable {
        let found: Bool
        let characterCount: Int
        let strategy: SelectionStrategy?
        let focusedRole: String?
        let attempts: [SelectionAttempt]
        let durationMs: Double
        let text: String?
        let matchesExpected: Bool?
        /// The selection mapped onto window-text spans (block structure + provenance).
        let spanIDs: [String]
        let coverage: Double?
        let coversWholePage: Bool?
        let structuredText: String?
    }

    struct WindowText: Codable {
        let spanCount: Int
        let onScreenSpanCount: Int
        let characterCount: Int
        let onScreenCharacterCount: Int
        let landmarkCounts: [String: Int]
        let nodesVisited: Int
        let maxDepthSeen: Int
        let nodesPrunedByDepth: Int
        let stopReason: WindowTextResult.StopReason
        let durationMs: Double
        let spans: [SourceSpan]
    }

    var tool = "notchy-probe 0.1"
    let snapshot: CaptureTargetSnapshot
    let snapshotMs: Double
    let accessibilityTrusted: Bool
    let activation: WebAccessibilityActivation?
    let webAreaFound: Bool
    let webAreaRetries: Int
    let limits: AccessibilityProbe.Limits
    let selection: Selection?
    let windowText: WindowText?
    let textIncluded: Bool
    let totalMs: Double
}

func landmarkLabel(_ landmark: String?) -> String {
    landmark.map { $0.replacingOccurrences(of: "AXLandmark", with: "").lowercased() } ?? "none"
}

func capture(_ target: ChromeTarget, snapshotMs: Double, started: ContinuousClock.Instant, options: Options) -> CaptureReport {
    let probe = AccessibilityProbe(limits: options.limits)
    var selection: CaptureReport.Selection?
    var windowText: CaptureReport.WindowText?

    if target.accessibilityTrusted {
        let result = probe.selectedText(pid: target.snapshot.pid, webArea: target.webArea)
        var matches: Bool?
        if let path = options.expectSelectionFile {
            guard let expected = try? String(contentsOfFile: path, encoding: .utf8) else { fail("cannot read \(path)") }
            matches = TextNormalizer.normalize(expected) == result.text
        }
        let text = target.webArea.map { probe.windowText(root: $0, viewport: target.viewport) }
        let mapping = result.text.flatMap { selected in
            text.map { SelectionMapper.map(selection: selected, spans: $0.spans) }
        }
        selection = .init(
            found: result.text != nil, characterCount: result.text?.count ?? 0, strategy: result.strategy,
            focusedRole: result.focusedRole, attempts: result.attempts, durationMs: result.durationMs,
            text: options.includeText ? result.text : nil, matchesExpected: matches,
            spanIDs: mapping?.spanIDs ?? [], coverage: mapping?.coverage, coversWholePage: mapping?.coversWholePage,
            structuredText: options.includeText ? mapping?.text : nil
        )
        printSelection(result, mapping: mapping, matches: matches)

        if let text {
            let onScreen = text.onScreenSpans
            windowText = .init(
                spanCount: text.spans.count, onScreenSpanCount: onScreen.count,
                characterCount: text.characterCount,
                onScreenCharacterCount: onScreen.reduce(0) { $0 + $1.text.count },
                landmarkCounts: Dictionary(grouping: text.spans, by: { landmarkLabel($0.landmark) }).mapValues(\.count),
                nodesVisited: text.nodesVisited, maxDepthSeen: text.maxDepthSeen,
                nodesPrunedByDepth: text.nodesPrunedByDepth, stopReason: text.stopReason,
                durationMs: text.durationMs,
                spans: options.includeText ? text.spans : text.spans.map(\.redacted)
            )
            printWindowText(text, show: options.show)
        } else {
            print("Window text   ✗ no AXWebArea found — Chrome did not expose web content")
        }
    }

    return CaptureReport(
        snapshot: target.snapshot, snapshotMs: snapshotMs, accessibilityTrusted: target.accessibilityTrusted,
        activation: target.activation, webAreaFound: target.webArea != nil, webAreaRetries: target.webAreaRetries,
        limits: options.limits, selection: selection, windowText: windowText,
        textIncluded: options.includeText, totalMs: started.elapsedMilliseconds
    )
}

// MARK: Printing

func yesNo(_ value: Bool) -> String { value ? "yes" : "no" }

func truncate(_ text: String, _ limit: Int = 110) -> String {
    let flat = text.replacingOccurrences(of: "\n", with: " ⏎ ")
    return flat.count > limit ? String(flat.prefix(limit)) + "…" : flat
}

func printTarget(_ target: ChromeTarget, snapshotMs: Double) {
    let s = target.snapshot
    let agreement = s.frontWindowOwnerPID.map { $0 == s.pid ? "agrees" : "DISAGREES (pid \($0))" } ?? "n/a"
    print("Target        \(s.appName ?? "?") (\(s.bundleIdentifier ?? "?")) pid \(s.pid), frontmost: \(yesNo(s.isFrontmost)), front window owner \(agreement) [\(String(format: "%.1f", snapshotMs)) ms]")
    guard target.accessibilityTrusted else {
        print("Accessibility ✗ not trusted — grant access to the app that launched this tool, then rerun")
        return
    }
    let size = s.windowFrame.map { "\(Int($0.width))×\(Int($0.height))" } ?? "?"
    print("Window        \"\(s.windowTitle ?? "<no title>")\" \(size), Chrome windows: \(s.chromeWindowCount)")
    print("URL           \(s.url ?? "<none>") (\(s.urlSource.rawValue)) → site: \(s.site.rawValue)")
    if !s.otherPaneURLs.isEmpty {
        let warning = s.paneChoice == .ambiguous ? "  ⚠ focus is in no pane — choice is a guess" : ""
        print("Panes         \(s.otherPaneURLs.count + 1) pages in window, chose \(s.paneChoice.rawValue)\(warning); others: \(s.otherPaneURLs.joined(separator: ", "))")
    }
    if let a = target.activation {
        let detail = a.enhancedUserInterfaceResult.map { ", AXEnhancedUserInterface: \($0)" } ?? ""
        print("Web AX        \(a.method.rawValue) (AXManualAccessibility: \(a.manualAccessibilityResult)\(detail)), retries: \(target.webAreaRetries)")
    }
}

func printSelection(_ result: SelectedTextResult, mapping: SelectionMapping?, matches: Bool?) {
    let ms = String(format: "%.1f", result.durationMs)
    if let text = result.text {
        print("Selection     ✓ \(text.count) chars via \(result.strategy!.rawValue), focused \(result.focusedRole ?? "?") [\(ms) ms]")
        if let mapping, let first = mapping.spanIDs.first, let last = mapping.spanIDs.last {
            let range = first == last ? first : "\(first)…\(last)"
            let whole = mapping.coversWholePage ? "  ⚠ covers most of the page (select-all?)" : ""
            print("Structure     \(mapping.spanIDs.count) spans (\(range)), \(Int(mapping.coverage * 100))% of selected text matched\(whole)")
        }
        let lines = (mapping?.text ?? text).split(separator: "\n", omittingEmptySubsequences: false)
        for line in lines.prefix(40) { print("              │ \(line)") }
        if lines.count > 40 { print("              │ … \(lines.count - 40) more lines") }
    } else {
        print("Selection     – none (focused \(result.focusedRole ?? "?")) [\(ms) ms]")
    }
    if let matches { print("Expected      \(matches ? "✓ exact normalised match" : "✗ MISMATCH")") }
    print("              attempts: " + result.attempts.map { "\($0.strategy.rawValue)[\($0.detail)]" }.joined(separator: "; "))
}

func printWindowText(_ result: WindowTextResult, show: Int) {
    let onScreen = result.onScreenSpans
    let landmarks = Dictionary(grouping: result.spans, by: { landmarkLabel($0.landmark) })
        .map { "\($0.key) \($0.value.count)" }.sorted().joined(separator: ", ")
    print("Window text   \(result.spans.count) spans / \(result.characterCount) chars (\(onScreen.count) spans on screen); \(result.nodesVisited) nodes, depth \(result.maxDepthSeen), pruned \(result.nodesPrunedByDepth), \(result.stopReason.rawValue) [\(String(format: "%.0f", result.durationMs)) ms]")
    print("              landmarks: \(landmarks)")
    for span in onScreen.prefix(show) {
        let tag = "\(landmarkLabel(span.landmark))/\(span.role.replacingOccurrences(of: "AX", with: ""))"
        print("  [\(span.id)] \(tag.padding(toLength: 22, withPad: " ", startingAt: 0)) \(truncate(span.text))")
    }
    if onScreen.count > show { print("  … \(onScreen.count - show) more on-screen spans") }
}

func printModel(_ report: LocalModelReport) {
    print("Model         \(report.canRun ? "✓" : "✗") \(report.status.rawValue) — \(report.guidance)")
    print("              locale \(report.currentLocale) supported: \(yesNo(report.currentLocaleSupported)); \(report.supportedLanguages.count) languages; \(report.osVersion)")
    if let smoke = report.smokeTest {
        if smoke.succeeded {
            print("Generation    ✓ \(String(format: "%.0f", smoke.latencyMs)) ms, followed embedded instruction: \(yesNo(smoke.followedEmbeddedInstruction ?? false))")
            print("              │ \(truncate(smoke.response ?? "", 400))")
        } else {
            print("Generation    ✗ \(smoke.error ?? "failed")")
        }
    }
}

func writeJSON<T: Encodable>(_ value: T, to path: String) {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    do {
        try encoder.encode(value).write(to: URL(fileURLWithPath: path))
        print("Report        written to \(path)")
    } catch {
        fail("could not write \(path): \(error)")
    }
}

/// Lets NSWorkspace process app-activation notifications; without a spinning run loop a
/// command-line tool can read a stale `frontmostApplication`.
func spinRunLoop(seconds: Double) {
    RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds))
}

// MARK: Commands

func runCheck(_ options: Options) async {
    let trusted = AccessibilityProbe.isTrusted(prompt: options.prompt)
    print("Accessibility \(trusted ? "✓ trusted" : "✗ not trusted") (granted to the launching app: Terminal, iTerm, VS Code…)")
    if !trusted { print("              System Settings › Privacy & Security › Accessibility, or rerun with --prompt") }
    let chrome = NSWorkspace.shared.runningApplications.filter { ChromeWindowDetector.isChrome(bundleIdentifier: $0.bundleIdentifier) }
    print("Chrome        \(chrome.isEmpty ? "✗ not running" : "✓ running: " + chrome.map { "\($0.bundleIdentifier ?? "?") pid \($0.processIdentifier)" }.joined(separator: ", "))")
    let front = NSWorkspace.shared.frontmostApplication
    print("Frontmost     \(front?.localizedName ?? "?") (\(front?.bundleIdentifier ?? "?"))")
    printModel(LocalModelAvailability.check())
}

func runModel(_ options: Options) async {
    var report = LocalModelAvailability.check()
    if options.generate { report.smokeTest = await LocalModelAvailability.smokeTest() }
    printModel(report)
    if let path = options.jsonPath { writeJSON(report, to: path) }
    exit(report.canRun && (report.smokeTest?.succeeded ?? true) ? 0 : 1)
}

func resolveTarget(_ options: Options) -> (ChromeTarget, Double)? {
    let start = ContinuousClock.now
    let detector = ChromeWindowDetector()
    do {
        let target = options.useRunningChrome ? try detector.snapshotRunningChrome() : try detector.snapshotFrontmost()
        return (target, start.elapsedMilliseconds)
    } catch {
        print("Target        ✗ \(error)")
        return nil
    }
}

func exitCode(for report: CaptureReport) -> Int32 {
    if !report.accessibilityTrusted { return 3 }
    if report.selection?.matchesExpected == false { return 4 }
    let gotText = (report.selection?.found ?? false) || (report.windowText?.spanCount ?? 0) > 0
    return gotText ? 0 : 1
}

func runCapture(_ options: Options) {
    if !options.useRunningChrome, options.delay > 0 {
        print("Switch to Chrome now — capturing in \(Int(options.delay.rounded(.up))) s…")
        var remaining = options.delay
        while remaining > 0 {
            let step = min(1, remaining)
            spinRunLoop(seconds: step)
            remaining -= step
        }
    } else {
        spinRunLoop(seconds: 0.05)
    }
    let started = ContinuousClock.now
    guard let (target, snapshotMs) = resolveTarget(options) else { exit(2) }
    printTarget(target, snapshotMs: snapshotMs)
    let report = capture(target, snapshotMs: snapshotMs, started: started, options: options)
    print("Total         \(String(format: "%.0f", report.totalMs)) ms")
    if let path = options.jsonPath { writeJSON(report, to: path) }
    exit(exitCode(for: report))
}

@MainActor
func runListen(_ options: Options) {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    var activations = 0
    var chromeIdentified = 0

    let hotKey = HotKey(keyCode: kVK_ANSI_N, modifiers: controlKey | optionKey) {
        activations += 1
        let started = ContinuousClock.now
        print("\n━━ Activation \(activations) ━━ \(Date().formatted(date: .omitted, time: .standard))")
        if let (target, snapshotMs) = resolveTarget(options) {
            chromeIdentified += 1
            printTarget(target, snapshotMs: snapshotMs)
            let report = capture(target, snapshotMs: snapshotMs, started: started, options: options)
            print("Total         \(String(format: "%.0f", report.totalMs)) ms")
            if let directory = options.jsonDirectory {
                try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
                writeJSON(report, to: "\(directory)/capture-\(activations).json")
            }
        }
        print("Tally         Chrome identified \(chromeIdentified)/\(activations)")
    }
    guard hotKey.isRegistered else { fail("could not register ⌃⌥N (OSStatus \(hotKey.status))", code: 1) }
    print("Listening. Bring Chrome to the front and press ⌃⌥N. Ctrl-C to quit.")
    print("Accessibility: \(AccessibilityProbe.isTrusted() ? "trusted" : "NOT trusted — only app identity will be captured")")
    withExtendedLifetime(hotKey) { app.run() }
}

// MARK: Entry point

// Line-buffer so `listen` output appears immediately when piped (e.g. through tee).
setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments.dropFirst()
let options = Options(arguments.dropFirst())
switch arguments.first {
case "check": await runCheck(options)
case "capture": runCapture(options)
case "listen": runListen(options)
case "model": await runModel(options)
default: print(usage)
}
