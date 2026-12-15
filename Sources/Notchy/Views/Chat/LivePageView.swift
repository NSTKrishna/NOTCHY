import AppKit
import SwiftUI
import NotchyCore

// MARK: - Header button

/// The header's Live button, with how many sessions are working anywhere.
struct LiveButton: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel

    var body: some View {
        let count = model.chat.workingCount
        CircleIconButton(systemImage: "dot.radiowaves.left.and.right", help: "Live sessions  ⌥L",
                         isSelected: model.page.isLive) {
            model.toggle(.live)
        }
        .overlay(alignment: .topTrailing) {
            if count > 0 {
                Text("\(count)")
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 4)
                    .frame(minWidth: 15, minHeight: 15)
                    .background(Capsule().fill(theme.accent))
                    .overlay(Capsule().strokeBorder(Color.black, lineWidth: 1.5))
                    .offset(x: 4, y: -3)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: count)
    }
}

// MARK: - Page

/// ⌥L: every session working now, in NOTCHY and anywhere else on this Mac, then ones that just
/// finished. Choosing one follows it step by step.
struct LivePageView: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel

    private var chat: ChatController { model.chat }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            titleRow
                .frame(height: NotchViewModel.Layout.pageTitleHeight)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    if case let .liveSession(id) = model.page {
                        if let session = chat.live.session(id: id) {
                            LiveSessionDetail(model: model, session: session)
                        } else {
                            LiveEmptyMessage(title: "That session is no longer active",
                                             detail: "Finished sessions stay here for ten minutes. Past ones are in History (⌥A).")
                        }
                    } else {
                        // Sessions joining or leaving the list slide in and out.
                        LiveList(model: model)
                            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: chat.live.sessions.map(\.id))
                    }
                }
                .padding(.bottom, 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    guard abs(height - model.livePageContentHeight) > 0.5 else { return }
                    withAnimation(NotchMotion.resize) { model.livePageContentHeight = height }
                    model.onShapeChange?()
                }
            }
            // Following one session, the newest step stays in view as more arrive.
            .defaultScrollAnchor(model.page == .live ? .top : .bottom)
            .frame(height: model.livePageHeight)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.92),
                                         .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        }
    }

    private var titleRow: some View {
        HStack(spacing: 8) {
            Button {
                if case .liveSession = model.page {
                    withAnimation(NotchMotion.resize) { model.page = .live }
                } else {
                    model.showChat()
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.secondaryText)
            .help(model.page == .live ? "Back to chat" : "All live sessions")

            Text(model.page == .live ? "Live" : "Session")
                .font(.system(size: 14, weight: .semibold, design: theme.proseDesign))
                .foregroundStyle(theme.primaryText)

            let working = chat.workingCount
            if working > 0 {
                HStack(spacing: 5) {
                    Circle().fill(Color.green).frame(width: 6, height: 6)
                    Text("\(working) working")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.secondaryText)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.white.opacity(0.07)))
                .transition(.opacity)
            }

            Spacer()
            Text("⌥L")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(theme.tertiaryText)
        }
    }
}

private struct LiveList: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel

    private var chat: ChatController { model.chat }

    var body: some View {
        let own = chat.runningConversations
        let sessions = chat.live.sessions
        VStack(alignment: .leading, spacing: 6) {
            if !model.settings.followOutsideSessions {
                LiveEmptyMessage(title: "Following sessions elsewhere is off",
                                 detail: "Turn on “Follow Sessions Everywhere” in Settings → Notch to see Claude Code and Codex sessions from your terminal and editors here.")
            } else if own.isEmpty, sessions.isEmpty {
                LiveEmptyMessage(title: "Nothing running right now",
                                 detail: "Start Claude Code or Codex anywhere (a terminal, VS Code, their apps) and it shows up here as it works.")
            }

            if !own.isEmpty {
                SectionLabel(text: "In NOTCHY")
                ForEach(own) { conversation in
                    if let turn = conversation.turns.last {
                        LiveRow(agent: chat.detectedAgent(id: conversation.agentID), agentID: conversation.agentID,
                                title: conversation.title, turn: turn, stepStarted: nil, turnStarted: nil,
                                project: conversation.workingDirectory.lastPathComponent, host: "NOTCHY",
                                lastEvent: conversation.updated, settings: model.settings) {
                            chat.open(conversation)
                            model.showChat()
                        }
                    }
                }
            }

            let working = sessions.filter { $0.isLive() }
            let finished = sessions.filter { !$0.isLive() }
            if !working.isEmpty {
                SectionLabel(text: "Working elsewhere")
                ForEach(working) { row(for: $0) }
            }
            if !finished.isEmpty {
                SectionLabel(text: "Recently finished")
                ForEach(finished) { row(for: $0) }
            }
        }
    }

    private func row(for session: LiveSession) -> some View {
        LiveRow(agent: chat.detectedAgent(id: session.agentID), agentID: session.agentID,
                title: session.title ?? session.turn.prompt, turn: session.turn,
                stepStarted: session.stepStarted, turnStarted: session.turnStarted,
                project: session.projectName, host: session.host, lastEvent: session.lastEvent,
                settings: model.settings) {
            withAnimation(NotchMotion.resize) { model.page = .liveSession(session.id) }
        }
        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
    }
}

private struct SectionLabel: View {
    @Environment(\.notchTheme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.tertiaryText)
            .padding(.leading, 4)
            .padding(.top, 4)
    }
}

/// One session: its agent, title, what it's doing this second, and where it runs.
private struct LiveRow: View {
    @Environment(\.notchTheme) private var theme
    let agent: DetectedAgent?
    let agentID: String
    let title: String
    let turn: AgentTurn
    let stepStarted: Date?
    let turnStarted: Date?
    let project: String?
    let host: String?
    let lastEvent: Date
    let settings: NotchSettings
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        // Colours follow the session's own agent, whichever agent the notch is talking to.
        let rowTheme = NotchTheme.resolve(agentID: agentID, settings: settings)
        Button(action: action) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let activity = NotchActivity.from(turn, stepStarted: stepStarted, now: context.date)
                let color = rowTheme.activityColor(activity.kind)
                HStack(alignment: .center, spacing: 11) {
                    ZStack(alignment: .bottomTrailing) {
                        if let agent { AgentIcon(agent: agent, size: 26) } else {
                            RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.1)).frame(width: 26, height: 26)
                        }
                        StatusDot(kind: activity.kind, color: color, working: turn.phase.isActive)
                            .offset(x: 4, y: 4)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            Text(timeLabel(activity: activity, now: context.date))
                                .font(.system(size: 11, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(turn.phase.isActive ? color : theme.tertiaryText)
                        }
                        HStack(spacing: 6) {
                            Text(activity.label)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(color)
                            Text(activity.detail + (activity.meta.map { " · \($0)" } ?? ""))
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let place = [project, host].compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                            Text(place)
                                .font(.system(size: 10.5))
                                .foregroundStyle(theme.tertiaryText)
                                .lineLimit(1)
                        }
                    }
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(theme.tertiaryText.opacity(hover.isHovering ? 1 : 0.5))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(hover.isHovering ? color.opacity(0.12) : Color.white.opacity(0.045)))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(turn.phase.isActive ? color.opacity(0.28) : Color.white.opacity(0.05)))
                .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
    }

    private func timeLabel(activity: NotchActivity, now: Date) -> String {
        if turn.phase.isActive {
            return turnStarted.map { LiveTime.elapsed(since: $0, now: now) } ?? "Working"
        }
        return LiveTime.ago(lastEvent, now: now)
    }
}

/// The badge on a session's logo: the flickering grid while it works, a mark once it's done.
private struct StatusDot: View {
    let kind: NotchActivity.Kind
    let color: Color
    let working: Bool

    var body: some View {
        ZStack {
            Circle().fill(Color.black).frame(width: 15, height: 15)
            if working {
                PixelGrid(color: color, size: 9)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 7.5, weight: .heavy))
                    .foregroundStyle(color)
            }
        }
    }

    private var symbol: String {
        switch kind {
        case .success: "checkmark"
        case .failed: "exclamationmark"
        case .stopped: "stop.fill"
        case .limited: "hourglass"
        default: "circle.fill"
        }
    }
}

// MARK: - One session

/// A session followed live: what was asked, each step as it happens, and the reply so far.
private struct LiveSessionDetail: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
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
                    .padding(.leading, 60)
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
            HStack(spacing: 10) {
                if let agent = chat.detectedAgent(id: session.agentID) { AgentIcon(agent: agent, size: 28) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title ?? session.turn.prompt)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    Text([session.projectName, session.host].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: 11))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    if session.isLive(at: context.date) { PixelGrid(color: color, size: 10) }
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
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(color.opacity(0.14)))
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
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
            Spacer()
            ActionPill(title: "Continue Here", systemImage: "arrow.turn.down.right", prominent: true) {
                chat.openSession(AgentSessionSummary(id: session.id, agentID: session.agentID,
                                                     title: session.title ?? session.turn.prompt,
                                                     workingDirectory: session.workingDirectory,
                                                     updated: session.lastEvent, path: session.path))
                model.showChat()
            }
            .disabled(session.isLive() || chat.isRunning)
            .help(session.isLive() ? "Wait for it to finish where it's running, then continue it in the notch"
                                   : "Continue this session in the notch")
        }
        .padding(.top, 2)
    }
}

/// The app a session runs in, when NOTCHY can bring it forward.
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

private struct LiveEmptyMessage: View {
    @Environment(\.notchTheme) private var theme
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(theme.accent.opacity(0.8))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text(detail)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 26)
    }
}

/// "3m 12s", "45s"; "just now", "4m ago".
enum LiveTime {
    static func elapsed(since start: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(start)))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m \(seconds % 60)s" }
        return "\(seconds / 3600)h \(seconds % 3600 / 60)m"
    }

    static func ago(_ date: Date, now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(date))
        if seconds < 45 { return "just now" }
        if seconds < 3600 { return "\(max(1, seconds / 60))m ago" }
        return "\(seconds / 3600)h ago"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
