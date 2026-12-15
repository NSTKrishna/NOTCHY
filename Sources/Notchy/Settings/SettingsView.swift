import AppKit
import SwiftUI
import NotchyCore

/// The sections of NOTCHY's menu bar panel.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, appearance, motion, shortcuts, agents, about

    var id: Self { self }

    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .motion: "Motion"
        case .shortcuts: "Shortcuts"
        case .agents: "Coding Agents"
        case .about: "About"
        }
    }

    var systemImage: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "paintpalette"
        case .motion: "wind"
        case .shortcuts: "command"
        case .agents: "sparkles"
        case .about: "info.circle"
        }
    }
}

/// Which section the panel shows. A `@StateObject` rather than `@State`: from the macOS 27 SDK
/// `@State` is a macro whose plugin ships only with Xcode.
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage

    init(page: SettingsPage = .general) {
        self.page = page
    }
}

/// NOTCHY's menu bar panel, on the system's glass: what's going on and a way into the notch at
/// the top, the switches people reach for most, then every setting by section.
struct MenuBarPanel: View {
    let store: AgentStore
    let settings: NotchSettings
    let chat: ChatController
    let openNotch: () -> Void
    @ObservedObject var navigation: SettingsNavigation

    static let size = CGSize(width: 420, height: 620)

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(store: store, chat: chat, openNotch: openNotch)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

            QuickSwitches(settings: settings)
                .padding(.horizontal, 16)
                .padding(.bottom, 14)

            SectionTabs(navigation: navigation)
                .padding(.horizontal, 16)

            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(navigation.page.title)
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.leading, 4)
                        .padding(.top, 14)
                    switch navigation.page {
                    case .general: GeneralPage(settings: settings)
                    case .appearance: AppearancePage(settings: settings)
                    case .motion: MotionPage(settings: settings)
                    case .shortcuts: ShortcutsPage(settings: settings)
                    case .agents: AgentsPage(store: store, settings: settings)
                    case .about: AboutPage(settings: settings)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
            .id(navigation.page) // Each section starts at the top.
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.025),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))

            PanelFooter()
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(PanelAurora(theme: NotchTheme.resolve(agentID: chat.agent?.id, settings: settings)))
        .environment(\.notchTheme, NotchTheme.resolve(agentID: chat.agent?.id, settings: settings))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Header

/// The app's mark, the agent the notch follows and what's working, and the way into the notch.
private struct PanelHeader: View {
    @Environment(\.notchTheme) private var theme
    let store: AgentStore
    let chat: ChatController
    let openNotch: () -> Void

    var body: some View {
        let working = chat.workingCount
        HStack(spacing: 12) {
            if let agent = chat.agent {
                AgentIcon(agent: agent, size: 34)
            } else {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(.white.opacity(0.1))
                    .frame(width: 34, height: 34)
                    .overlay(Image(nsImage: MenuBarIcon.image(working: false)).renderingMode(.template))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Perch")
                    .font(.system(size: 14, weight: .bold))
                    .tracking(0.4)
                HStack(spacing: 6) {
                    Circle()
                        .fill(working > 0 ? Color.green : Color.white.opacity(0.3))
                        .frame(width: 6, height: 6)
                    Text(statusLine(working: working))
                        .font(.system(size: 12))
                        .foregroundStyle(SettingsStyle.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Button(action: openNotch) {
                Label("Open Notch", systemImage: "arrow.up.and.down.and.sparkles")
                    .labelStyle(.titleOnly)
                    .font(.system(size: 12.5, weight: .semibold))
                    .padding(.horizontal, 14)
                    .frame(height: 30)
                    .background(Capsule().fill(theme.accentFill))
                    .foregroundStyle(theme.onAccent)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Open the notch")
            .disabled(chat.agent == nil)
        }
    }

    private func statusLine(working: Int) -> String {
        guard let agent = chat.agent else {
            return store.hasScanned ? "No coding agent found" : "Looking for coding agents…"
        }
        switch working {
        case 0: return "\(agent.definition.name) · Idle"
        case 1: return "\(agent.definition.name) · 1 session working"
        default: return "\(agent.definition.name) · \(working) sessions working"
        }
    }
}

// MARK: - Quick switches

/// The settings people change most, one click each.
private struct QuickSwitches: View {
    @Bindable var settings: NotchSettings

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                QuickSwitch(title: "Auto-approve", systemImage: "bolt.shield", onImage: "bolt.shield.fill", isOn: $settings.autoApprove)
                QuickSwitch(title: "Haptics", systemImage: "hand.tap", onImage: "hand.tap.fill", isOn: $settings.hapticsEnabled)
            }
            GridRow {
                QuickSwitch(title: "Activity in notch", systemImage: "circle.dotted.circle", onImage: "circle.dotted.circle.fill", isOn: $settings.showActivityWhileClosed)
                QuickSwitch(title: "Follow everywhere", systemImage: "dot.radiowaves.left.and.right", onImage: "dot.radiowaves.left.and.right",
                            isOn: $settings.followOutsideSessions)
            }
        }
    }
}

private struct QuickSwitch: View {
    @Environment(\.notchTheme) private var theme
    let title: String
    let systemImage: String
    let onImage: String
    @Binding var isOn: Bool
    @StateObject private var hover = HoverState()

    var body: some View {
        Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { isOn.toggle() }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: isOn ? onImage : systemImage)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 13, weight: .medium))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(isOn ? AnyShapeStyle(theme.accentFill) : AnyShapeStyle(Color.white.opacity(0.1))))
                    .foregroundStyle(isOn ? .white : .white.opacity(0.75))
                VStack(alignment: .leading, spacing: 0) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text(isOn ? "On" : "Off")
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsStyle.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.white.opacity(hover.isHovering ? 0.12 : 0.07)))
            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(.white.opacity(0.06)))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

// MARK: - Sections

/// One icon per section; the chosen one sits on a lifted pill.
private struct SectionTabs: View {
    @ObservedObject var navigation: SettingsNavigation
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsPage.allCases) { page in
                let isSelected = navigation.page == page
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.82)) { navigation.page = page }
                } label: {
                    Image(systemName: page.systemImage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isSelected ? .white : .white.opacity(0.6))
                        .frame(maxWidth: .infinity, minHeight: 30)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(.white.opacity(0.16))
                                    .matchedGeometryEffect(id: "tab", in: selection)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(page.title)
                .accessibilityLabel(page.title)
            }
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.22)))
    }
}

// MARK: - Footer

private struct PanelFooter: View {
    var body: some View {
        HStack {
            Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
                .font(.system(size: 11))
                .foregroundStyle(SettingsStyle.tertiary)
            Spacer()
            Button("Quit Perch") { NSApp.terminate(nil) }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(SettingsStyle.secondary)
                .keyboardShortcut("q")
        }
        .padding(.horizontal, 18)
        .frame(height: 38)
        .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
    }
}

/// The theme's light under the panel's glass: the same glows as the open notch, softer.
private struct PanelAurora: View {
    let theme: NotchTheme

    var body: some View {
        if theme.glow.isEmpty {
            Color.clear
        } else {
            // A midnight base, so the panel reads the same over a white page as over a dark one,
            // then the light.
            ZStack {
            theme.body.opacity(0.72)
            GeometryReader { proxy in
                let w = proxy.size.width, h = proxy.size.height
                ZStack {
                    glow(theme.glow[0], at: CGPoint(x: w * 0.1, y: h * 0.06), radius: w * 0.62, strength: 0.42)
                    glow(theme.glow[1 % theme.glow.count], at: CGPoint(x: w * 0.95, y: h * 0.18), radius: w * 0.45, strength: 0.26)
                    glow(theme.glow[2 % theme.glow.count], at: CGPoint(x: w * 0.8, y: h * 0.98), radius: w * 0.7, strength: 0.3)
                }
            }
            }
            .drawingGroup()
            .allowsHitTesting(false)
        }
    }

    private func glow(_ color: Color, at center: CGPoint, radius: CGFloat, strength: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [color.opacity(strength), color.opacity(0)], center: .center,
                                 startRadius: 0, endRadius: radius))
            .frame(width: radius * 2, height: radius * 2)
            .position(center)
    }
}
