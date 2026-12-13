import SwiftUI
import NotchyCore

/// NOTCHY's settings. For now: which coding agents NOTCHY may use.
struct SettingsView: View {
    let store: AgentStore

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    LabeledContent("Notch uses") {
                        Text(store.mostActiveAgent.map(\.definition.name) ?? "No agent yet")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Notch")
                } footer: {
                    Text("The notch talks to whichever agent you're using: one with a session running now, otherwise the one you used last. Switch agents from the logo in the notch. Claude Code and Codex are supported for now.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Section {
                    if !store.hasScanned {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Looking for coding agents…").foregroundStyle(.secondary)
                        }
                    } else if store.installed.isEmpty {
                        Text("No coding agents were found on this Mac.")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.installed) { agent in
                            AgentSettingsRow(agent: agent, store: store)
                        }
                    }
                } header: {
                    Text("Coding agents on this Mac")
                } footer: {
                    Text("Shown agents appear in the notch. For them NOTCHY checks whether a session is running and reads their session logs, on this Mac only, for the notch's History and Folders pages. It never changes an agent's settings. Agents run with their safe defaults: Claude Code declines edits it can't ask about; Codex runs read-only.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if store.hasScanned, !store.notInstalled.isEmpty {
                    Section("Also supported, not found") {
                        ForEach(store.notInstalled) { agent in
                            NotFoundRow(agent: agent)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if store.isScanning {
                    ProgressView().controlSize(.small)
                    Text("Scanning…").font(.callout).foregroundStyle(.secondary)
                } else if let lastScan = store.lastScan {
                    Text("Last checked \(lastScan.formatted(date: .omitted, time: .shortened))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Scan Again") {
                    Task { await store.rescan(rereadShellPath: true) }
                }
                .disabled(store.isScanning)
                .help("Look for agents again, including ones installed since NOTCHY started")
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(minWidth: 520, minHeight: 480)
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
                Text(agent.definition.name).font(.body.weight(.medium))

                if let command = agent.commandLine {
                    detail("terminal", [
                        "Command line",
                        store.version(of: agent),
                        ExecutableSearchPath.abbreviatingHome(command.path, home: home),
                    ])
                }
                ForEach(agent.apps, id: \.path) { app in
                    detail("macwindow", [app.name, app.version, ExecutableSearchPath.abbreviatingHome(app.path, home: home)])
                }
                if let data = agent.dataDirectory {
                    detail("folder", ["Settings folder", ExecutableSearchPath.abbreviatingHome(data, home: home)])
                }
                if AgentChatBackend(agentID: agent.id) == nil || agent.commandLine == nil {
                    Text(agent.commandLine == nil && AgentChatBackend(agentID: agent.id) != nil
                         ? "Notch chat needs its command-line tool"
                         : "Notch chat not supported yet")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                } else if store.mostActiveAgent?.id == agent.id {
                    Text("Most active: the notch uses this")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                if enabled {
                    let activity = store.activity(of: agent)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(activity.isActive ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 6, height: 6)
                        Text([activitySummary(activity), sessionHosts(activity)].compactMap { $0 }.joined(separator: " "))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
        .padding(.vertical, 4)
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
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

private struct NotFoundRow: View {
    let agent: DetectedAgent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(agent.definition.name)
            Text(lookedFor).font(.caption).foregroundStyle(.secondary)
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
