import AppKit
import SwiftUI
import NotchyCore

/// Perch's menu bar panel, on the system's glass: what's going on and a way into the notch at the
/// top, the switches people reach for most, then the few remaining settings on one short page.
struct MenuBarPanel: View {
    let store: AgentStore
    let settings: NotchSettings
    let chat: ChatController
    let openNotch: () -> Void

    static let size = CGSize(width: 420, height: 600)

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(store: store, chat: chat, openNotch: openNotch)
                .padding(.horizontal, 16)
                .padding(.top, 16)
                .padding(.bottom, 12)

            QuickSwitches(settings: settings)
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

            ScrollView(.vertical) {
                SimpleSettings(settings: settings, store: store, chat: chat)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .top, endPoint: .bottom))

            PanelFooter()
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Header

/// The app's mark, the agent the notch follows and what's working, and the way into the notch.
private struct PanelHeader: View {
    let store: AgentStore
    let chat: ChatController
    let openNotch: () -> Void

    var body: some View {
        let working = chat.workingCount
        HStack(spacing: 12) {
            if let agent = chat.agent {
                AgentPet(agent: agent, mood: chat.petMood(for: agent.id), size: 38, greets: true)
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
                    .background(Capsule().fill(.white.opacity(0.92)))
                    .foregroundStyle(.black)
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
                    .background(Circle().fill(isOn ? Color.accentColor : .white.opacity(0.1)))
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
