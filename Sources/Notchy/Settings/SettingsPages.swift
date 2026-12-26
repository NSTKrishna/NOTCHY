import AppKit
import SwiftUI
import NotchyCore

/// Everything Perch lets you set: the few choices people make, and the rest folded under More.
/// Nothing personal (no name or account). Finer tuning (hover delay, haptic strength, animation
/// style, reply font) keeps its sensible default.
struct SimpleSettings: View {
    @Bindable var settings: NotchSettings
    let store: AgentStore
    let chat: ChatController
    /// Brings the unfolded rows into view.
    let revealMore: () -> Void
    static let moreID = "more"
    @StateObject private var showsMore = ToggleState()
    @StateObject private var confirmReset = ToggleState()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SettingsCard {
                if !store.hasScanned {
                    SettingsRow(title: "Looking for coding agents…") { ProgressView().controlSize(.small) }
                } else if chatAgents.isEmpty {
                    SettingsRow(title: "No coding agent found",
                                subtitle: "Install Claude Code or Codex, then open this again.") { EmptyView() }
                } else {
                    ForEach(chatAgents) { agent in
                        AgentRow(agent: agent, store: store, mood: chat.petMood(for: agent.id))
                    }
                }
            }

            SettingsCard {
                SettingsToggle(title: "Approve automatically", subtitle: "Agents work without asking you first",
                               isOn: $settings.autoApprove)
                SettingsToggle(title: "Open on hover", isOn: $settings.expandOnHover)
                SettingsRow(title: "Side dock") {
                    SettingsMenu(options: SideDockGeometry.Side.allCases, selection: $settings.dockSide) { $0.title }
                }
                SettingsToggle(title: "Open at login", subtitle: settings.launchAtLoginError, isOn: $settings.launchAtLogin)
            }

            moreButton.id(Self.moreID)
            if showsMore.isOn {
                more.transition(.opacity.combined(with: .offset(y: -8)))
            }
        }
        .onAppear {
            // Development aid, as `NOTCHY_SETTINGS=1` opens the panel: `more` unfolds it too.
            if ProcessInfo.processInfo.environment["NOTCHY_SETTINGS"] == "more" { toggleMore() }
        }
    }

    /// The agents the notch can talk to.
    private var chatAgents: [DetectedAgent] { store.installed.filter { AgentChatBackend(agentID: $0.id) != nil } }

    /// Under the voice: what is being played, since the first sample waits for the model to load.
    private func voiceNote(alone: Bool) -> String? {
        switch chat.speech.sampling {
        case .making: "Getting a sample ready…"
        case .playing: "Playing a sample…"
        case nil: alone ? "More with scripts/get-voice.sh --voices" : nil
        }
    }

    private func toggleMore() {
        withAnimation(NotchMotion.resize) { showsMore.isOn.toggle() }
        guard showsMore.isOn else { return }
        // Once the rows are there to scroll to.
        DispatchQueue.main.async { withAnimation(NotchMotion.resize) { revealMore() } }
    }

    private var moreButton: some View {
        Button {
            toggleMore()
        } label: {
            HStack(spacing: 5) {
                Text("More")
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(showsMore.isOn ? 90 : 0))
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(SettingsStyle.secondary)
            .padding(.horizontal, 4)
            .frame(height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsMore.isOn ? "Shown" : "Hidden")
    }

    /// Set once, if ever.
    private var more: some View {
        // Only with the neural voice installed: the system voice is chosen in System Settings.
        let voices = KokoroVoice.voices
        return SettingsCard {
            SettingsRow(title: "Theme") {
                SettingsMenu(options: ThemeChoice.all, selection: themeChoice) { $0.name }
            }
            SettingsRow(title: "Display") {
                SettingsMenu(options: NotchSettings.DisplayChoice.allCases, selection: $settings.display) { $0.title }
            }
            if !voices.isEmpty {
                SettingsRow(title: "Call voice", subtitle: voiceNote(alone: voices.count == 1)) {
                    SettingsMenu(options: voices, selection: Binding(
                        get: { CallVoice.chosen(settings.callVoice, from: voices) },
                        set: { voice in
                            settings.callVoice = voice.id
                            // Heard as it is picked, before a call uses it. In a call the next sentence is the sample.
                            if chat.call == nil { chat.speech.sample(voice) }
                        })) { $0.name }
                }
            }
            SettingsToggle(title: "Show work in the closed notch", isOn: $settings.showActivityWhileClosed)
            SettingsToggle(title: "Follow sessions in other apps", isOn: $settings.followOutsideSessions)
            SettingsToggle(title: "Trackpad taps", isOn: $settings.hapticsEnabled)
            SettingsRow(title: "Reset settings") {
                HStack(spacing: 12) {
                    if confirmReset.isOn {
                        Button("Cancel") { confirmReset.isOn = false }
                        Button("Reset") {
                            settings.resetToDefaults()
                            confirmReset.isOn = false
                        }
                        .foregroundStyle(Color(red: 1.0, green: 0.45, blue: 0.42))
                    } else {
                        Button("Reset…") { confirmReset.isOn = true }
                            .foregroundStyle(SettingsStyle.secondary)
                    }
                }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold))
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

/// One coding agent: its pet, whether it's running, and a switch to show it in the notch.
private struct AgentRow: View {
    let agent: DetectedAgent
    let store: AgentStore
    let mood: PetMood

    var body: some View {
        let enabled = store.isEnabled(agent)
        HStack(spacing: 11) {
            AgentPet(agent: agent, mood: enabled ? mood : .idle, size: 32, isAwake: enabled, greets: true)
                .opacity(enabled ? 1 : 0.4)
            VStack(alignment: .leading, spacing: 1) {
                Text(agent.definition.name).font(.system(size: 13, weight: .medium))
                Text(enabled ? activitySummary(store.activity(of: agent)) : "Hidden")
                    .font(.system(size: 11.5))
                    .foregroundStyle(SettingsStyle.secondary)
            }
            Spacer(minLength: 12)
            Toggle(agent.definition.name, isOn: Binding(get: { enabled }, set: { store.setEnabled($0, for: agent) }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .help(enabled ? "Shown in the notch" : "Hidden from the notch")
        }
        .padding(.horizontal, SettingsStyle.inset)
        .frame(minHeight: 52)
        .animation(.easeOut(duration: 0.2), value: enabled)
    }
}
