import AppKit
import SwiftUI
import NotchyCore

/// Everything Perch lets you set, on one short page under the quick switches: nothing personal
/// (no name or account), and only the choices people actually make. Finer tuning (hover delay,
/// haptic strength, animation style, reply font) keeps its sensible default.
struct SimpleSettings: View {
    @Bindable var settings: NotchSettings
    let store: AgentStore
    let chat: ChatController
    @StateObject private var confirmReset = ToggleState()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard {
                SettingsRow(title: "Launch at Login", subtitle: settings.launchAtLoginError) {
                    Toggle("", isOn: $settings.launchAtLogin).toggleStyle(.switch).labelsHidden()
                }
                SettingsRow(title: "Open on Hover", subtitle: settings.expandOnHover ? nil : "Off: click the notch or the side tab to open it") {
                    Toggle("", isOn: $settings.expandOnHover).toggleStyle(.switch).labelsHidden()
                }
                SettingsRow(title: "Theme") {
                    SettingsMenu(options: ThemeChoice.all, selection: themeChoice) { $0.name }
                }
                SettingsRow(title: "Display") {
                    SettingsMenu(options: NotchSettings.DisplayChoice.allCases, selection: $settings.display) { $0.title }
                }
                SettingsRow(title: "Voice Shortcut",
                            subtitle: chat.voiceShortcutTaken
                                ? "Another app is using it"
                                : "From any app: opens the notch and listens; sends when you stop talking") {
                    KeyCap(text: "⌃⌥V")
                }
            }

            Text("Coding Agents")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(SettingsStyle.secondary)
                .padding(.leading, 4)
                .padding(.top, 6)
            SettingsCard {
                if !store.hasScanned {
                    SettingsRow(title: "Looking for coding agents…") { ProgressView().controlSize(.small) }
                } else if store.installed.isEmpty {
                    SettingsRow(title: "No coding agents found",
                                subtitle: "Install Claude Code or Codex, then open this panel again.") { EmptyView() }
                } else {
                    ForEach(store.installed) { agent in
                        AgentRow(agent: agent, store: store)
                    }
                }
            }

            SettingsCard {
                SettingsRow(title: "Reset Settings") {
                    if confirmReset.isOn {
                        HStack(spacing: 10) {
                            Button("Cancel") { confirmReset.isOn = false }
                            Button("Reset") {
                                settings.resetToDefaults()
                                confirmReset.isOn = false
                            }
                            .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.42))
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                    } else {
                        Button("Reset…") { confirmReset.isOn = true }
                            .buttonStyle(.plain)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(SettingsStyle.secondary)
                    }
                }
            }
        }
    }

    /// Match each agent's own colours, or one theme for all.
    private var themeChoice: Binding<ThemeChoice> {
        Binding(
            get: { ThemeChoice.all.first { $0.id == (settings.matchAgentTheme ? ThemeChoice.matchAgent : settings.themePreset) }
                   ?? ThemeChoice.all[0] },
            set: { choice in
                settings.customAccentHex = nil
                if choice.id == ThemeChoice.matchAgent {
                    settings.matchAgentTheme = true
                } else {
                    settings.matchAgentTheme = false
                    settings.themePreset = choice.id
                }
            })
    }
}

/// An item in the Theme menu.
struct ThemeChoice: Identifiable, Hashable {
    let id: String
    let name: String

    static let matchAgent = "agent"
    static let all: [ThemeChoice] = [ThemeChoice(id: matchAgent, name: "Match Coding Agent")]
        + NotchTheme.presets.map { ThemeChoice(id: $0.id, name: $0.name) }
}

/// One coding agent: its logo, whether it's running, and a switch to show it in the notch.
private struct AgentRow: View {
    let agent: DetectedAgent
    let store: AgentStore

    var body: some View {
        let enabled = store.isEnabled(agent)
        HStack(spacing: 12) {
            AgentIcon(agent: agent, size: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(agent.definition.name).font(.system(size: 13.5, weight: .medium))
                HStack(spacing: 5) {
                    let activity = store.activity(of: agent)
                    Circle()
                        .fill(enabled && activity.isActive ? Color.green : Color.white.opacity(0.3))
                        .frame(width: 6, height: 6)
                    Text(enabled ? activitySummary(activity) : "Hidden from the notch")
                        .font(.system(size: 11.5))
                        .foregroundStyle(SettingsStyle.secondary)
                }
            }
            Spacer(minLength: 12)
            Toggle("", isOn: Binding(get: { enabled }, set: { store.setEnabled($0, for: agent) }))
                .toggleStyle(.switch)
                .labelsHidden()
                .help(enabled ? "Shown in the notch" : "Hidden from the notch")
        }
        .padding(.horizontal, 20)
        .frame(minHeight: SettingsStyle.rowHeight)
    }
}
