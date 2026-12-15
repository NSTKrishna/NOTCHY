import AppKit
import SwiftUI
import NotchyCore

private var appVersion: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
}

// MARK: - General

struct GeneralPage: View {
    @Bindable var settings: NotchSettings

    var body: some View {
        ProfileHeader()
            .padding(.bottom, 8)

        SettingsCard {
            SettingsRow(title: "Launch at Login", subtitle: settings.launchAtLoginError) {
                Toggle("", isOn: $settings.launchAtLogin).toggleStyle(.switch).labelsHidden()
            }
        }

        SettingsSectionHeader(title: "Behavior")
        SettingsCard {
            SettingsRow(title: "Haptic Touch", subtitle: "A tap on the trackpad when the notch opens") {
                Toggle("", isOn: $settings.hapticsEnabled).toggleStyle(.switch).labelsHidden()
            }
            SettingsRow(title: "Haptic Strength") {
                HStack(spacing: 12) {
                    Button("Try") { Haptics.play(settings, force: true) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(SettingsStyle.secondary)
                        .help("Feel the current strength")
                    SettingsMenu(options: NotchSettings.HapticStrength.allCases, selection: $settings.hapticStrength) { $0.title }
                }
            }
            .disabled(!settings.hapticsEnabled)
            .opacity(settings.hapticsEnabled ? 1 : 0.45)
            SettingsRow(title: "Haptic on Reply", subtitle: "A tap when the agent finishes answering") {
                Toggle("", isOn: $settings.hapticOnReply).toggleStyle(.switch).labelsHidden()
            }
            .disabled(!settings.hapticsEnabled)
            .opacity(settings.hapticsEnabled ? 1 : 0.45)
            SettingsRow(title: "Expand on Hover", subtitle: settings.expandOnHover ? nil : "Off: click the notch to open it") {
                Toggle("", isOn: $settings.expandOnHover).toggleStyle(.switch).labelsHidden()
            }
            SettingsRow(title: "Hover Sensitivity", subtitle: "How long the pointer rests before the notch opens") {
                SettingsMenu(options: NotchSettings.HoverSensitivity.allCases, selection: $settings.hoverSensitivity) { $0.title }
            }
            .disabled(!settings.expandOnHover)
            .opacity(settings.expandOnHover ? 1 : 0.45)
        }
        SettingsFootnote(text: "Haptics need a Force Touch trackpad. macOS sets the intensity; Strong taps twice.")

        SettingsSectionHeader(title: "Display")
        SettingsCard {
            SettingsRow(title: "Display") {
                SettingsMenu(options: NotchSettings.DisplayChoice.allCases, selection: $settings.display) { $0.title }
            }
        }
        SettingsFootnote(text: "Choose which screen shows the notch. Without a built-in notched display, NOTCHY draws one on the main display.")
    }
}

/// The page header: the person using this Mac, and NOTCHY's version.
private struct ProfileHeader: View {
    private var name: String { NSFullUserName().isEmpty ? NSUserName() : NSFullUserName() }

    private var initials: String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        VStack(spacing: 8) {
            Circle()
                .fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.16)], startPoint: .top, endPoint: .bottom))
                .overlay(Circle().strokeBorder(.white.opacity(0.12)))
                .overlay(Text(initials).font(.system(size: 30, weight: .semibold, design: .rounded)))
                .frame(width: 84, height: 84)
            Text(name).font(.system(size: 17, weight: .bold))
            Text("NOTCHY \(appVersion)").font(.system(size: 12)).foregroundStyle(SettingsStyle.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Appearance

struct AppearancePage: View {
    @Bindable var settings: NotchSettings

    var body: some View {
        SettingsCard {
            HStack(spacing: 16) {
                if settings.matchAgentTheme {
                    ThemePreview(theme: NotchTheme.resolve(agentID: "claude-code", settings: settings), caption: "Claude Code")
                    ThemePreview(theme: NotchTheme.resolve(agentID: "codex", settings: settings), caption: "Codex")
                } else {
                    ThemePreview(theme: NotchTheme.resolve(agentID: nil, settings: settings), caption: "Every agent")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
        }

        SettingsSectionHeader(title: "Theme")
        SettingsCard {
            SettingsRow(title: "Match Coding Agent",
                        subtitle: "Claude Code in terracotta, Codex in indigo. Turn off to pick your own.") {
                Toggle("", isOn: $settings.matchAgentTheme.animation(.smooth(duration: 0.25)))
                    .toggleStyle(.switch).labelsHidden()
            }
            if !settings.matchAgentTheme {
                PresetGrid(settings: settings)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                SettingsRow(title: "Accent Color", subtitle: settings.customAccentHex == nil ? "From the theme" : settings.customAccentHex) {
                    HStack(spacing: 10) {
                        if settings.customAccentHex != nil {
                            Button("Reset") { settings.customAccentHex = nil }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(SettingsStyle.secondary)
                        }
                        ColorPicker("", selection: Binding(
                            get: { Color(hex: settings.customAccentHex ?? "") ?? NotchTheme.preset(settings.themePreset).accent },
                            set: { settings.customAccentHex = $0.hexString }
                        ), supportsOpacity: false)
                        .labelsHidden()
                    }
                }
            }
        }

        SettingsSectionHeader(title: "Text")
        SettingsCard {
            SettingsRow(title: "Reply Font") {
                Picker("", selection: $settings.proseStyle) {
                    ForEach(NotchSettings.ProseStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
        }
        SettingsFootnote(text: "The notch itself always stays black, so it blends with the camera housing.")
    }
}

/// The preset swatches. Choosing one clears a custom accent colour.
private struct PresetGrid: View {
    let settings: NotchSettings

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 74), spacing: 10)], spacing: 14) {
            ForEach(NotchTheme.presets) { preset in
                let selected = settings.themePreset == preset.id && settings.customAccentHex == nil
                Button {
                    withAnimation(.smooth(duration: 0.2)) {
                        settings.themePreset = preset.id
                        settings.customAccentHex = nil
                    }
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle().fill(preset.theme.surface)
                            Circle().fill(preset.theme.accent).padding(7)
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(preset.theme.onAccent)
                            }
                        }
                        .frame(width: 38, height: 38)
                        .overlay(Circle().strokeBorder(selected ? Color.white : .white.opacity(0.12), lineWidth: selected ? 2 : 1))
                        Text(preset.name)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(selected ? .white : SettingsStyle.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A small notch drawn in a theme: header, input with its send button, a line of reply, and
/// the closed activity indicator.
private struct ThemePreview: View {
    let theme: NotchTheme
    let caption: String

    var body: some View {
        VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 6) {
                    Circle().fill(theme.accent).frame(width: 9, height: 9)
                    Capsule().fill(theme.secondaryText.opacity(0.5)).frame(width: 46, height: 5)
                    Spacer()
                    Circle().fill(.white.opacity(0.1)).frame(width: 13, height: 13)
                    Circle().fill(theme.accent).frame(width: 13, height: 13)
                }
                Text("Three things stand between you and a calm launch.")
                    .font(.system(size: 10.5, design: theme.proseDesign))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)
                HStack {
                    Text("Ask anything…").font(.system(size: 10)).foregroundStyle(theme.tertiaryText)
                    Spacer()
                    Circle().fill(theme.accent).frame(width: 16, height: 16)
                        .overlay(Image(systemName: "arrow.up").font(.system(size: 8, weight: .bold)).foregroundStyle(theme.onAccent))
                }
                .padding(.leading, 9).padding(.trailing, 4)
                .frame(height: 24)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.surface))
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 12)
            .frame(width: 210)
            .background(NotchShape(topCornerRadius: 8, bottomCornerRadius: 16).fill(.black).padding(.horizontal, -8))

            HStack(spacing: 6) {
                PixelGrid(color: theme.activityColor(.reading), size: 10)
                ShimmerLabel(text: "Reading files", color: theme.activityColor(.reading), size: 11)
            }
            .padding(.horizontal, 14)
            .frame(height: 26)
            .background(NotchShape(topCornerRadius: 6, bottomCornerRadius: 12).fill(.black).padding(.horizontal, -6))

            Text(caption).font(.system(size: 11, weight: .medium)).foregroundStyle(SettingsStyle.secondary)
        }
        .environment(\.notchTheme, theme)
    }
}

// MARK: - Motion

struct MotionPage: View {
    @Bindable var settings: NotchSettings

    var body: some View {
        SettingsCard {
            SettingsRow(title: "Animation Style", subtitle: settings.motionStyle.detail) {
                Picker("", selection: $settings.motionStyle) {
                    ForEach(NotchSettings.MotionStyle.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            SettingsRow(title: "Swell on Hover", subtitle: "The closed notch grows a little under the pointer") {
                Toggle("", isOn: $settings.hoverSwell).toggleStyle(.switch).labelsHidden()
            }
        }

        SettingsSectionHeader(title: "While the agent works")
        SettingsCard {
            SettingsRow(title: "Activity Indicator", subtitle: "The agent's logo and a loader beside the camera while it works") {
                Toggle("", isOn: $settings.showActivityWhileClosed).toggleStyle(.switch).labelsHidden()
            }
            SettingsRow(title: "Follow Sessions Everywhere", subtitle: "Claude Code and Codex sessions started in a terminal, an editor or their apps", badge: "New") {
                Toggle("", isOn: $settings.followOutsideSessions).toggleStyle(.switch).labelsHidden()
            }
        }
        SettingsFootnote(text: "With the notch closed, the working agent's logo shows on one side of the camera and a loader with one word (Thinking, Running, Needs you) on the other, then “Done” for a moment. Sessions elsewhere are followed through the logs the agents keep on this Mac; nothing leaves it. Open them all with ⌥L.")
    }
}

// MARK: - Shortcuts

struct ShortcutsPage: View {
    @Bindable var settings: NotchSettings

    var body: some View {
        SettingsCard {
            SettingsRow(title: "Page Shortcuts", subtitle: "Work only while the notch is open, so ⌥A and ⌥B still type å and ∫ elsewhere") {
                Toggle("", isOn: $settings.pageShortcuts).toggleStyle(.switch).labelsHidden()
            }
        }

        SettingsSectionHeader(title: "In the notch")
        SettingsCard {
            shortcut("History", keys: ["⌥", "A"]).opacity(settings.pageShortcuts ? 1 : 0.45)
            shortcut("Folders", keys: ["⌥", "B"]).opacity(settings.pageShortcuts ? 1 : 0.45)
            shortcut("Send", keys: ["↩"])
            shortcut("New line", keys: ["⌥", "↩"])
            shortcut("Put the notch away", keys: ["esc"])
        }
    }

    private func shortcut(_ title: String, keys: [String]) -> some View {
        SettingsRow(title: title) {
            HStack(spacing: 4) { ForEach(keys, id: \.self) { KeyCap(text: $0) } }
        }
    }
}

// MARK: - Coding agents

struct AgentsPage: View {
    let store: AgentStore
    @Bindable var settings: NotchSettings

    var body: some View {
        SettingsCard {
            SettingsRow(title: "Auto-approve",
                        subtitle: "Agents run tools and edit files without asking, in sessions you start from the notch",
                        badge: "New") {
                Toggle("", isOn: $settings.autoApprove).toggleStyle(.switch).labelsHidden()
            }
        }
        SettingsFootnote(text: "Off, each command, file change or tool the agent wants waits for you in the notch. On, they're allowed as they come, including anything already waiting. Sessions started elsewhere still ask in their own app.")

        SettingsCard {
            SettingsRow(title: "Notch Uses",
                        subtitle: "The agent with a session running now, otherwise the one you used last. Switch from the logo in the notch.") {
                Text(store.mostActiveAgent.map(\.definition.name) ?? "No agent yet")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(SettingsStyle.secondary)
            }
        }

        SettingsSectionHeader(title: "On this Mac")
        SettingsCard {
            if !store.hasScanned {
                SettingsRow(title: "Looking for coding agents…") { ProgressView().controlSize(.small) }
            } else if store.installed.isEmpty {
                SettingsRow(title: "No coding agents were found on this Mac.") { EmptyView() }
            } else {
                ForEach(store.installed) { agent in
                    AgentSettingsRow(agent: agent, store: store)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 10)
                }
            }
            SettingsRow(title: "Scan Again", subtitle: store.lastScan.map { "Last checked \($0.formatted(date: .omitted, time: .shortened))" }) {
                if store.isScanning {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Scan") { Task { await store.rescan(rereadShellPath: true) } }
                }
            }
        }
        SettingsFootnote(text: "For shown agents NOTCHY checks whether a session is running and reads their session logs, on this Mac only, for the History and Folders pages. It never changes an agent's settings. Claude Code declines edits it can't ask about; Codex runs read-only.")

        if store.hasScanned, !store.notInstalled.isEmpty {
            SettingsSectionHeader(title: "Also supported, not found")
            SettingsCard {
                ForEach(store.notInstalled) { agent in
                    NotFoundRow(agent: agent)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

private struct AgentSettingsRow: View {
    let agent: DetectedAgent
    let store: AgentStore

    private var home: String { NSHomeDirectory() }

    var body: some View {
        let enabled = store.isEnabled(agent)
        HStack(alignment: .top, spacing: 12) {
            AgentIcon(agent: agent, size: 32)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 7) {
                    Text(agent.definition.name).font(.system(size: 13.5, weight: .semibold))
                    if store.mostActiveAgent?.id == agent.id { SettingsBadge(text: "In use") }
                }
                if let command = agent.commandLine {
                    detail("terminal", ["Command line", store.version(of: agent),
                                        ExecutableSearchPath.abbreviatingHome(command.path, home: home)])
                }
                ForEach(agent.apps, id: \.path) { app in
                    detail("macwindow", [app.name, app.version, ExecutableSearchPath.abbreviatingHome(app.path, home: home)])
                }
                if let data = agent.dataDirectory {
                    detail("folder", ["Settings folder", ExecutableSearchPath.abbreviatingHome(data, home: home)])
                }
                if let capabilities = store.capabilities(of: agent), agent.commandLine != nil {
                    Label(capabilities.approvals ? "Approvals in the notch · resume · model choice"
                                                 : "Read-only in the notch: this version can't take approvals",
                          systemImage: capabilities.approvals ? "checkmark.shield" : "lock")
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsStyle.secondary)
                }
                if AgentChatBackend(agentID: agent.id) == nil || agent.commandLine == nil {
                    Text(agent.commandLine == nil && AgentChatBackend(agentID: agent.id) != nil
                         ? "Notch chat needs its command-line tool"
                         : "Notch chat not supported yet")
                        .font(.system(size: 11))
                        .foregroundStyle(SettingsStyle.tertiary)
                }
                if enabled {
                    let activity = store.activity(of: agent)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(activity.isActive ? Color.green : Color.white.opacity(0.3))
                            .frame(width: 6, height: 6)
                        Text([activitySummary(activity), sessionHosts(activity)].compactMap { $0 }.joined(separator: " "))
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(SettingsStyle.secondary)
                    .padding(.top, 2)
                }
            }

            Spacer(minLength: 12)

            Toggle("Show \(agent.definition.name) in the notch", isOn: Binding(
                get: { store.isEnabled(agent) },
                set: { store.setEnabled($0, for: agent) }
            ))
            .toggleStyle(.switch)
            .labelsHidden()
        }
    }

    private func detail(_ symbol: String, _ parts: [String?]) -> some View {
        Label {
            Text(parts.compactMap { $0 }.joined(separator: " · "))
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.system(size: 11))
        .foregroundStyle(SettingsStyle.secondary)
    }
}

private struct NotFoundRow: View {
    let agent: DetectedAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(agent.definition.name).font(.system(size: 13, weight: .medium))
            Text(lookedFor).font(.system(size: 11)).foregroundStyle(SettingsStyle.secondary)
        }
    }

    /// What NOTCHY searched for, so the user can tell why it wasn't found.
    private var lookedFor: String {
        let commands = agent.definition.commandNames.joined(separator: " or ")
        let hasApp = !agent.definition.bundleIdentifiers.isEmpty
        var text = switch (commands.isEmpty, hasApp) {
        case (false, true): "No \(commands) command or app found"
        case (false, false): "No \(commands) command found"
        default: "App not found"
        }
        if let data = agent.dataDirectory {
            text += " (its settings folder \(ExecutableSearchPath.abbreviatingHome(data, home: NSHomeDirectory())) exists)"
        }
        return text
    }
}

// MARK: - About

struct AboutPage: View {
    let settings: NotchSettings
    @StateObject private var confirmReset = ToggleState()

    var body: some View {
        VStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.black)
                .overlay(NotchShape(topCornerRadius: 4, bottomCornerRadius: 8).fill(Color(white: 0.16))
                    .frame(width: 34, height: 10), alignment: .top)
                .overlay(StatusOrb(size: 16, color: .white))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.12)))
                .frame(width: 76, height: 76)
            Text("NOTCHY").font(.system(size: 18, weight: .bold, design: .serif))
            Text("Version \(appVersion)").font(.system(size: 12)).foregroundStyle(SettingsStyle.secondary)
            Text("Your coding agents, in the notch.").font(.system(size: 12)).foregroundStyle(SettingsStyle.tertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 10)

        SettingsCard {
            SettingsRow(title: "Source Code", subtitle: "github.com/NSTKrishna/NOTCHY") {
                Link("Open", destination: URL(string: "https://github.com/NSTKrishna/NOTCHY")!)
            }
            SettingsRow(title: "Reset All Settings", subtitle: "Haptics, hover, theme and motion back to how NOTCHY ships") {
                if confirmReset.isOn {
                    HStack(spacing: 8) {
                        Button("Cancel") { confirmReset.isOn = false }
                        Button("Reset") {
                            settings.resetToDefaults()
                            confirmReset.isOn = false
                        }
                        .tint(.red)
                    }
                } else {
                    Button("Reset…") { confirmReset.isOn = true }
                }
            }
            SettingsRow(title: "Quit NOTCHY") {
                Button("Quit") { NSApp.terminate(nil) }
            }
        }
    }
}
