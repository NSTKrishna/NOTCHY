import AppKit
import Observation
import NotchyCore
import ServiceManagement

/// The user's preferences. Each one is saved the moment it changes, and the notch reads them
/// live, so a change in Settings shows up without reopening anything.
@MainActor
@Observable
final class NotchSettings {
    enum HapticStrength: String, CaseIterable, Identifiable {
        case light, medium, strong
        var id: Self { self }
        var title: String { rawValue.capitalized }
    }

    /// How long the pointer rests on the notch before it opens.
    enum HoverSensitivity: String, CaseIterable, Identifiable {
        case instant, balanced, deliberate
        var id: Self { self }
        var title: String { rawValue.capitalized }
        var delay: Duration {
            switch self {
            case .instant: .milliseconds(40)
            case .balanced: .milliseconds(120)
            case .deliberate: .milliseconds(320)
            }
        }
    }

    enum MotionStyle: String, CaseIterable, Identifiable {
        case smooth, snappy, reduced
        var id: Self { self }
        var title: String { rawValue.capitalized }
        var detail: String {
            switch self {
            case .smooth: "Unhurried springs that settle without a bounce"
            case .snappy: "Quicker, livelier springs"
            case .reduced: "Short fades, no springs"
            }
        }
    }

    enum DisplayChoice: String, CaseIterable, Identifiable {
        case automatic, main
        var id: Self { self }
        var title: String {
            switch self {
            case .automatic: "Built-in Display"
            case .main: "Main Display"
            }
        }
    }

    enum ProseStyle: String, CaseIterable, Identifiable {
        case automatic, sans, serif, rounded
        var id: Self { self }
        var title: String { self == .automatic ? "Theme" : rawValue.capitalized }
    }

    // MARK: Behaviour

    var hapticsEnabled: Bool { didSet { save(hapticsEnabled, "hapticsEnabled") } }
    var hapticStrength: HapticStrength { didSet { save(hapticStrength.rawValue, "hapticStrength") } }
    var hapticOnReply: Bool { didSet { save(hapticOnReply, "hapticOnReply") } }
    var expandOnHover: Bool { didSet { save(expandOnHover, "expandOnHover") } }
    var hoverSensitivity: HoverSensitivity { didSet { save(hoverSensitivity.rawValue, "hoverSensitivity") } }
    var display: DisplayChoice { didSet { save(display.rawValue, "display") } }

    /// The edge of the screen the side dock is on.
    var dockSide: SideDockGeometry.Side { didSet { save(dockSide.rawValue, "dockSide") } }

    /// The Kokoro voice a call speaks with, as its file is named (`af_heart`).
    var callVoice: String { didSet { save(callVoice, "callVoice") } }

    // MARK: Appearance

    /// On: each agent's own theme (Claude terracotta, Codex indigo). Off: `themePreset`.
    var matchAgentTheme: Bool { didSet { save(matchAgentTheme, "matchAgentTheme") } }
    var themePreset: String { didSet { save(themePreset, "themePreset") } }
    /// The user's own accent colour over the preset, as `#RRGGBB`; `nil` keeps the preset's.
    var customAccentHex: String? { didSet { save(customAccentHex, "customAccentHex") } }
    var proseStyle: ProseStyle { didSet { save(proseStyle.rawValue, "proseStyle") } }

    // MARK: Motion and notch

    var motionStyle: MotionStyle {
        didSet {
            save(motionStyle.rawValue, "motionStyle")
            NotchMotion.style = motionStyle
        }
    }
    var hoverSwell: Bool { didSet { save(hoverSwell, "hoverSwell") } }
    var showActivityWhileClosed: Bool { didSet { save(showActivityWhileClosed, "showActivityWhileClosed") } }
    var pageShortcuts: Bool { didSet { save(pageShortcuts, "pageShortcuts") } }
    /// Follow Claude Code and Codex sessions started anywhere (terminal, editor, their apps).
    var followOutsideSessions: Bool {
        didSet {
            save(followOutsideSessions, "followOutsideSessions")
            onFollowOutsideSessionsChange?(followOutsideSessions)
        }
    }
    @ObservationIgnored var onFollowOutsideSessionsChange: ((Bool) -> Void)?
    /// Agents run their tools without asking: every request from a session NOTCHY runs is
    /// allowed as it arrives. Off unless the user turns it on.
    var autoApprove: Bool {
        didSet {
            save(autoApprove, "autoApprove")
            onAutoApproveChange?(autoApprove)
        }
    }
    @ObservationIgnored var onAutoApproveChange: ((Bool) -> Void)?

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func bool(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        func value<T: RawRepresentable>(_ key: String, _ fallback: T) -> T where T.RawValue == String {
            guard let raw = defaults.string(forKey: key), let stored = T(rawValue: raw) else { return fallback }
            return stored
        }
        hapticsEnabled = bool("hapticsEnabled", true)
        hapticStrength = value("hapticStrength", .medium)
        hapticOnReply = bool("hapticOnReply", true)
        expandOnHover = bool("expandOnHover", true)
        hoverSensitivity = value("hoverSensitivity", .balanced)
        display = value("display", .automatic)
        dockSide = value("dockSide", .right)
        callVoice = defaults.string(forKey: "callVoice") ?? CallVoice.standard.id
        matchAgentTheme = bool("matchAgentTheme", true)
        themePreset = defaults.string(forKey: "themePreset") ?? "graphite"
        customAccentHex = defaults.string(forKey: "customAccentHex")
        proseStyle = value("proseStyle", .automatic)
        motionStyle = value("motionStyle", .smooth)
        hoverSwell = bool("hoverSwell", true)
        showActivityWhileClosed = bool("showActivityWhileClosed", true)
        pageShortcuts = bool("pageShortcuts", true)
        followOutsideSessions = bool("followOutsideSessions", true)
        autoApprove = bool("autoApprove", false)
        NotchMotion.style = motionStyle
    }

    /// Puts every preference back to how NOTCHY ships.
    func resetToDefaults() {
        hapticsEnabled = true; hapticStrength = .medium; hapticOnReply = true
        expandOnHover = true; hoverSensitivity = .balanced; display = .automatic; dockSide = .right
        matchAgentTheme = true; themePreset = "graphite"; customAccentHex = nil; proseStyle = .automatic
        motionStyle = .smooth; hoverSwell = true; showActivityWhileClosed = true; pageShortcuts = true
        followOutsideSessions = true; autoApprove = false; callVoice = CallVoice.standard.id
    }

    private func save(_ value: Any?, _ key: String) {
        if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
    }

    // MARK: Launch at login

    /// Whether NOTCHY opens when you log in, as macOS has it (the user can also change it in
    /// System Settings › General › Login Items).
    var launchAtLogin: Bool {
        get {
            _ = launchAtLoginRevision // Re-read after a change.
            return SMAppService.mainApp.status == .enabled
        }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                launchAtLoginError = nil
            } catch {
                launchAtLoginError = error.localizedDescription
            }
            launchAtLoginRevision += 1
        }
    }
    private(set) var launchAtLoginError: String?
    private var launchAtLoginRevision = 0
}

extension SideDockGeometry.Side: Identifiable {
    public var id: Self { self }
    var title: String { self == .left ? "Left" : "Right" }
}

/// Trackpad haptics, as the user has set them up. They need a Force Touch trackpad; on other
/// Macs macOS simply does nothing.
@MainActor
enum Haptics {
    static func play(_ settings: NotchSettings, force: Bool = false) {
        guard settings.hapticsEnabled || force else { return }
        let performer = NSHapticFeedbackManager.defaultPerformer
        switch settings.hapticStrength {
        case .light:
            performer.perform(.alignment, performanceTime: .now)
        case .medium:
            performer.perform(.levelChange, performanceTime: .now)
        case .strong:
            // macOS has no intensity control; a quick double tap reads as a firmer one.
            performer.perform(.generic, performanceTime: .now)
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(70))
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            }
        }
    }
}
