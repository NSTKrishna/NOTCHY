import AppKit
import SwiftUI

/// A named theme the user can choose in Settings › Appearance.
struct NotchThemePreset: Identifiable {
    let id: String
    let name: String
    let theme: NotchTheme
}

extension NotchTheme {
    static let presets: [NotchThemePreset] = [
        NotchThemePreset(id: "graphite", name: "Graphite", theme: .neutral),
        NotchThemePreset(id: "claude", name: "Terracotta", theme: .claude),
        NotchThemePreset(id: "codex", name: "Indigo", theme: .codex),
        NotchThemePreset(id: "midnight", name: "Midnight", theme: .derived(from: Color(red: 0.30, green: 0.55, blue: 1.0))),
        NotchThemePreset(id: "aurora", name: "Aurora", theme: .derived(from: Color(red: 0.18, green: 0.83, blue: 0.75))),
        NotchThemePreset(id: "forest", name: "Forest", theme: .derived(from: Color(red: 0.30, green: 0.80, blue: 0.45))),
        NotchThemePreset(id: "ember", name: "Ember", theme: .derived(from: Color(red: 1.0, green: 0.62, blue: 0.26))),
        NotchThemePreset(id: "rose", name: "Rose", theme: .derived(from: Color(red: 1.0, green: 0.42, blue: 0.60))),
        NotchThemePreset(id: "lavender", name: "Lavender", theme: .derived(from: Color(red: 0.72, green: 0.58, blue: 0.96))),
    ]

    static func preset(_ id: String) -> NotchTheme {
        presets.first { $0.id == id }?.theme ?? .neutral
    }

    /// The theme the notch should use, given the agent it talks to and the user's settings.
    @MainActor
    static func resolve(agentID: String?, settings: NotchSettings) -> NotchTheme {
        var theme: NotchTheme
        if settings.matchAgentTheme {
            theme = forAgent(agentID)
        } else if let hex = settings.customAccentHex, let accent = Color(hex: hex) {
            theme = .derived(from: accent)
        } else {
            theme = preset(settings.themePreset)
        }
        switch settings.proseStyle {
        case .automatic: break
        case .sans: theme.proseDesign = .default
        case .serif: theme.proseDesign = .serif
        case .rounded: theme.proseDesign = .rounded
        }
        return theme
    }

    /// A full theme from one accent colour: surfaces and text faintly tinted with its hue, and an
    /// activity palette of neighbouring hues.
    static func derived(from accent: Color) -> NotchTheme {
        let base = NSColor(accent).usingColorSpace(.sRGB) ?? .systemBlue
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        base.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        func color(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat) -> Color {
            Color(hue: Double((h + 1).truncatingRemainder(dividingBy: 1)), saturation: Double(min(max(s, 0), 1)),
                  brightness: Double(min(max(b, 0), 1)))
        }
        let text = color(hue, 0.05, 0.97)
        // Light accents need dark symbols on top of them.
        let luminance = 0.299 * base.redComponent + 0.587 * base.greenComponent + 0.114 * base.blueComponent
        return NotchTheme(
            accent: accent,
            onAccent: luminance > 0.72 ? .black : .white,
            surface: color(hue, saturation * 0.3, 0.12),
            raised: color(hue, saturation * 0.3, 0.17),
            hairline: text.opacity(0.08),
            primaryText: text.opacity(0.95),
            secondaryText: text.opacity(0.58),
            tertiaryText: text.opacity(0.36),
            proseDesign: .default,
            activity: [
                color(hue, saturation * 0.55, 1),
                accent,
                color(hue - 0.06, saturation, brightness),
                color(hue + 0.06, saturation, brightness),
                color(hue, saturation * 0.35, 1),
            ])
    }
}

extension Color {
    /// `#RRGGBB`.
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }

    var hexString: String {
        let color = NSColor(self).usingColorSpace(.sRGB) ?? .white
        return String(format: "#%02X%02X%02X", Int(round(color.redComponent * 255)),
                      Int(round(color.greenComponent * 255)), Int(round(color.blueComponent * 255)))
    }
}
