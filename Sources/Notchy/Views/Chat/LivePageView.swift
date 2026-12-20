import AppKit
import SwiftUI
import NotchyCore

// MARK: - Page

/// One session working now, followed step by step.
struct LiveSessionPage: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let id: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            backRow
            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    if let session = model.chat.live.session(id: id) {
                        LiveSessionDetail(model: model, session: session)
                    } else {
                        Text("This session has finished. You'll find it in Chats.")
                            .font(.system(size: 12))
                            .foregroundStyle(theme.secondaryText)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                }
                .padding(.bottom, PageFade.height)
            }
            .frame(maxHeight: .infinity)
            .mask(PageFade())
            // The newest step stays in view as more arrive; a short session still starts at the top.
            .defaultScrollAnchor(.bottom)
            .defaultScrollAnchor(.top, for: .alignment)
        }
    }

    private var backRow: some View {
        Button {
            model.show(.history(folder: nil))
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
                Text("Chats")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 4)
            .frame(height: 22)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Back to your chats")
    }
}

/// The sessions working this second, in Perch and anywhere else on this Mac: first in the dock's
/// Chats, and not there at all when nothing is.
struct WorkingNow: View {
    let model: SideDockModel

    private var chat: ChatController { model.chat }

    var body: some View {
        let own = chat.runningConversations, elsewhere = chat.live.working
        VStack(alignment: .leading, spacing: 6) {
            if !own.isEmpty || !elsewhere.isEmpty {
                SectionLabel(text: "Working now")
            }
            ForEach(own) { conversation in
                if let turn = conversation.turns.last {
                    LiveRow(agent: chat.detectedAgent(id: conversation.agentID), agentID: conversation.agentID,
                            title: conversation.title, turn: turn, turnStarted: nil,
                            place: conversation.workingDirectory.lastPathComponent, settings: model.settings) {
                        chat.open(conversation)
                        model.openChat()
                    }
                    .transition(Self.arrival)
                }
            }
            ForEach(elsewhere) { session in
                LiveRow(agent: chat.detectedAgent(id: session.agentID), agentID: session.agentID,
                        title: session.title ?? session.turn.prompt, turn: session.turn, turnStarted: session.turnStarted,
                        place: session.projectName ?? session.host, settings: model.settings) {
                    model.show(.liveSession(session.id))
                }
                .transition(Self.arrival)
            }
        }
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: own.map(\.id))
        .animation(.spring(response: 0.36, dampingFraction: 0.86), value: elsewhere.map(\.id))
    }

    private static let arrival = AnyTransition.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity)
}

struct SectionLabel: View {
    @Environment(\.notchTheme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.tertiaryText)
            .padding(.leading, 10)
            .padding(.top, 4)
    }
}

/// One session at work: its agent's pet, its title, what it's doing and where.
private struct LiveRow: View {
    @Environment(\.notchTheme) private var theme
    let agent: DetectedAgent?
    let agentID: String
    let title: String
    let turn: AgentTurn
    let turnStarted: Date?
    let place: String?
    let settings: NotchSettings
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        let activity = NotchActivity.from(turn)
        // Colours follow the session's own agent, whichever agent the notch is talking to.
        let color = NotchTheme.resolve(agentID: agentID, settings: settings).activityColor(activity.kind)
        Button(action: action) {
            HStack(spacing: 11) {
                if let agent { AgentPet(agent: agent, mood: PetMood(activity.kind), size: 32) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Text(activity.label)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(color)
                            .fixedSize()
                        if let place {
                            Text("in \(place)").foregroundStyle(theme.tertiaryText).truncationMode(.middle)
                        }
                    }
                    .font(.system(size: 11.5))
                    .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let turnStarted {
                    // Only the clock ticks, not the row.
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text(LiveTime.elapsed(since: turnStarted, now: context.date))
                            .font(.system(size: 11, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(hover.isHovering ? 0.12 : 0.07)))
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
    }
}

// MARK: - One session

/// A session followed live: what was asked, each step as it happens, and the reply so far.
private struct LiveSessionDetail: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let session: LiveSession

    private var chat: ChatController { model.chat }

    var body: some View {
        let sessionTheme = NotchTheme.resolve(agentID: session.agentID, settings: model.settings)
        VStack(alignment: .leading, spacing: 12) {
            header(theme: sessionTheme)

            if !session.turn.prompt.isEmpty {
                Text(session.turn.prompt)
                    .font(.system(size: 13))
                    .lineLimit(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(theme.raised))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.leading, 36)
            }

            if !session.turn.steps.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    let steps = session.turn.steps.suffix(14)
                    if session.turn.steps.count > steps.count {
                        Text("\(session.turn.steps.count - steps.count) earlier steps")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.tertiaryText)
                    }
                    ForEach(Array(steps)) { StepRow(step: $0) }
                }
                .environment(\.notchTheme, sessionTheme)
            }

            if !session.turn.text.isEmpty {
                MarkdownText(markdown: session.turn.text, isStreaming: false)
                    .environment(\.notchTheme, sessionTheme)
            } else if session.isWorking, session.turn.currentStep == nil {
                ThinkingLine(text: "Thinking…")
                    .environment(\.notchTheme, sessionTheme)
            }

            actions
        }
        .padding(.horizontal, 4)
    }

    private func header(theme sessionTheme: NotchTheme) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let activity = NotchActivity.from(session.turn, stepStarted: session.stepStarted, now: context.date)
            let color = sessionTheme.activityColor(activity.kind)
            // The status goes under the title rather than beside it, so neither crowds out the other.
            HStack(alignment: .top, spacing: 10) {
                if let agent = chat.detectedAgent(id: session.agentID) { AgentPet(agent: agent, mood: PetMood(activity.kind), size: 34) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title ?? session.turn.prompt)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(2)
                    if let place = [session.projectName, session.host].compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                        Text(place)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    HStack(spacing: 6) {
                        Text(activity.label)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(color)
                        if session.isLive(at: context.date), let start = session.turnStarted {
                            Text(LiveTime.elapsed(since: start, now: context.date))
                                .font(.system(size: 11))
                                .monospacedDigit()
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .fixedSize()
                    .padding(.horizontal, 9)
                    .frame(height: 24)
                    .background(Capsule().fill(color.opacity(0.14)))
                    .padding(.top, 5)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var actions: some View {
        // The main action leads; the others follow, on a second line where there's no room.
        FlowLayout(spacing: 8, lineSpacing: 8) {
            ActionPill(title: "Continue Here", systemImage: "arrow.turn.down.right", prominent: true) {
                chat.openSession(AgentSessionSummary(id: session.id, agentID: session.agentID,
                                                     title: session.title ?? session.turn.prompt,
                                                     workingDirectory: session.workingDirectory,
                                                     updated: session.lastEvent, path: session.path))
                model.openChat()
            }
            .help(session.isLive() ? "Continue this session in the notch; it keeps running in \(session.host ?? "its app") too"
                                   : "Continue this session in the notch")
            if let app = HostApp(host: session.host) {
                ActionPill(title: "Open \(app.name)", systemImage: "arrow.up.forward.app") {
                    app.open(folder: session.workingDirectory)
                }
            }
            if let folder = session.workingDirectory {
                ActionPill(title: "Show Folder", systemImage: "folder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: folder)])
                }
            }
        }
        .padding(.top, 2)
    }
}

/// The app a session runs in, when Perch can bring it forward.
private struct HostApp {
    let name: String
    let bundleID: String

    init?(host: String?) {
        switch host {
        case "VS Code": (name, bundleID) = ("VS Code", "com.microsoft.VSCode")
        case "Codex app": (name, bundleID) = ("Codex", "com.openai.codex")
        case "Claude app": (name, bundleID) = ("Claude", "com.anthropic.claudefordesktop")
        default: return nil
        }
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil else { return nil }
    }

    /// Brings the app forward, on the session's project where it can open folders.
    func open(folder: String?) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        if bundleID == "com.microsoft.VSCode", let folder {
            NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: app, configuration: configuration)
        } else {
            NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        }
    }
}

private struct ActionPill: View {
    @Environment(\.notchTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    let systemImage: String
    var prominent = false
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(!isEnabled ? theme.tertiaryText
                                 : prominent ? theme.onAccent : theme.primaryText.opacity(0.9))
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Capsule().fill(!isEnabled ? Color.white.opacity(0.05)
                                           : prominent ? theme.accent.opacity(hover.isHovering ? 1 : 0.9)
                                           : Color.white.opacity(hover.isHovering ? 0.14 : 0.08)))
                .overlay(Capsule().strokeBorder(Color.white.opacity(isEnabled ? 0 : 0.06)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

/// "3m 12s", "45s".
enum LiveTime {
    static func elapsed(since start: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
