import AppKit
import SwiftUI
import NotchyCore

/// The open notch: header beside the camera housing, the conversation, and the input. Only the
/// chat: everything around it is in the side dock.
struct NotchChatView: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
    let openSettings: () -> Void
    let dismiss: () -> Void

    private var chat: ChatController { model.chat }

    var body: some View {
        VStack(spacing: 0) {
            ChatHeader(model: model)
                .frame(height: model.headerHeight)
            chatBody
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NotchViewModel.Layout.horizontalPadding)
        .foregroundStyle(theme.primaryText)
        // While files are dragged over it, the notch says it will take them.
        .overlay {
            if model.isDropTargeted {
                DropHint()
                    .padding(.top, model.headerHeight)
                    .padding(.bottom, NotchViewModel.Layout.bottomPadding)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var chatBody: some View {
        VStack(spacing: 0) {
            if let conversation = chat.current, !conversation.turns.isEmpty {
                TranscriptView(model: model, conversation: conversation)
                    .id(conversation.id) // A different conversation starts collapsed again.
                    .frame(height: model.visibleTranscriptHeight)
                    .padding(.top, NotchViewModel.Layout.sectionSpacing - 4)
            }

            Group {
                if chat.agent == nil, !chat.hasLookedForAgents {
                    Text("Looking for coding agents…")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: NotchViewModel.Layout.inputHeight)
                } else if chat.agent == nil {
                    ChooseAgentPrompt(openSettings: openSettings)
                } else {
                    Composer(chat: chat, settings: model.settings, focusRequest: model.inputFocusRequest,
                             dismiss: dismiss)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                withAnimation(NotchMotion.resize) { model.composerHeight = height }
            }
            .padding(.top, chat.current?.turns.isEmpty == false ? NotchViewModel.Layout.sectionSpacing : 4)
        }
    }
}

// MARK: - Header

/// Left of the camera housing: the agent's logo and the conversation's title. Right of it: what
/// the agent is doing, just as the closed notch shows it, or nothing while it's idle. Everything
/// else (past chats, folders, the agent and its model) lives in the side dock.
private struct ChatHeader: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel

    private var chat: ChatController { model.chat }

    /// The turn under way in the conversation on screen, whether Perch runs it or another app does.
    private var activeTurn: AgentTurn? {
        if let turn = chat.latestTurn, turn.phase.isActive { return turn }
        if let turn = chat.currentOutsideSession?.turn, turn.phase.isActive { return turn }
        return nil
    }

    var body: some View {
        // Only while open: closed, the preview has a loader of its own, and this one would turn unseen.
        let activity = model.isOpen ? activeTurn.map { NotchActivity.from($0) } : nil
        HStack(spacing: 0) {
            HStack(spacing: 8) {
                if let agent = chat.agent {
                    AgentPet(agent: agent, mood: activity.map { PetMood($0.kind) } ?? .idle, size: 26, isAwake: model.isOpen, greets: true)
                        .help(agent.definition.name)
                    Text(chat.current?.title ?? "New chat")
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    StatusOrb(size: 12)
                    Text("Perch")
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                }
            }
            .padding(.trailing, 8)
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: model.geometry.closedSize.width + 4) // Camera housing.

            HStack(spacing: 0) {
                if let activity {
                    CompactStatus(activity: activity, color: theme.activityColor(activity.kind), isWorking: true)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
            .animation(.easeOut(duration: 0.18), value: activity == nil)
        }
        .padding(.top, 2)
    }
}

// MARK: - Composer

/// Attachments (if any) above the input bar.
private struct Composer: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let settings: NotchSettings
    let focusRequest: Int
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let request = chat.currentApprovals.first {
                ApprovalCard(request: request, position: 1, total: chat.currentApprovals.count, chat: chat, settings: settings)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let question = chat.currentQuestion {
                QuestionCard(question: question, chat: chat)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let elsewhere = chat.pendingApprovals.first {
                OtherSessionApprovals(count: chat.pendingApprovals.count) { chat.showConversation(for: elsewhere) }
            } else if let elsewhere = chat.pendingQuestions.first {
                OtherSessionApprovals(questions: chat.pendingQuestions.count) { chat.showConversation(for: elsewhere) }
            }
            if let notice = chat.notice {
                NoticePill(notice: notice)
                    .transition(.asymmetric(insertion: .scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity),
                                            removal: .opacity))
            }
            // Why the mic can't listen, when it can't.
            if case let .unavailable(problem) = chat.voice.state {
                VoiceProblem(text: problem) { chat.voice.dismissProblem() }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            if let stage = chat.call?.stage {
                CallBar(stage: stage, level: chat.voice.level, talk: { chat.callTalk() }, end: { chat.endCall() })
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            InputBar(chat: chat, settings: settings, focusRequest: focusRequest, dismiss: dismiss)
        }
        .animation(.smooth(duration: 0.2), value: chat.call != nil)
    }
}

private struct InputBar: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let settings: NotchSettings
    let focusRequest: Int
    let dismiss: () -> Void
    @FocusState private var focused: Bool

    /// The text and the attachment tiles start on the same line.
    private static let inset: CGFloat = 14
    private static let tileSide: CGFloat = 54

    private var placeholder: String {
        if chat.voice.isListening { return "Listening…" }
        if chat.currentQuestion != nil { return "Type your answer…" }
        // A session still running elsewhere: the message joins it there.
        if let live = chat.currentOutsideSession { return "Message this \(live.host.map { $0 + " " } ?? "")session…" }
        if !chat.attachments.isEmpty { return "Add a message, or just send" }
        // A new chat works in the project folder: say which, where it matters.
        let folder = chat.projectFolder
        guard chat.current == nil, folder.standardizedFileURL.path != NSHomeDirectory() else { return "Ask anything…" }
        return "Ask anything in \(folder.lastPathComponent)…"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !chat.attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(chat.attachments, id: \.self) { url in
                            AttachmentTile(url: url, side: Self.tileSide) { chat.removeAttachment(url) }
                                .transition(.scale(scale: 0.6, anchor: .bottomLeading).combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, Self.inset)
                }
                .frame(height: Self.tileSide)
                .padding(.top, 12)
                .transition(.opacity)
            }
            textRow
        }
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(theme.surface))
        .overlay(GrainOverlay(opacity: 0.08).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(theme.hairline))
        .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .onTapGesture { focused = true }
        .onChange(of: focusRequest) { focused = true }
    }

    private var textRow: some View {
        HStack(alignment: .center, spacing: 6) {
            TextField(placeholder, text: Binding(get: { chat.draft }, set: { chat.draft = $0 }), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(1...5)
                .focused($focused)
                .onSubmit { chat.send() }
                .onExitCommand(perform: dismiss)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)

            AutoApproveButton(settings: settings)
            if chat.call == nil {
                BareIconButton(systemImage: "phone", help: "Start a call: talk to the agent and hear its questions and replies") {
                    chat.startCall()
                }
            }
            VoiceButton(voice: chat.voice) { chat.toggleVoice() }
            BareIconButton(systemImage: "plus", help: "Attach files") { chat.chooseAttachments() }
            SendButton(chat: chat)
                .padding(.leading, 2)
        }
        .padding(.leading, Self.inset)
        .padding(.trailing, 8)
        .frame(minHeight: NotchViewModel.Layout.inputHeight)
    }
}

/// Send when there's something to send; stop while the agent works.
private struct SendButton: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    @StateObject private var hover = HoverState()

    var body: some View {
        // With an answer typed for the agent's question, the button sends it; otherwise it stops the turn.
        let running = chat.isRunning && !chat.canAnswer
        let active = running || chat.canSend || chat.canAnswer
        Button {
            running ? chat.stop() : chat.send()
        } label: {
            ZStack {
                Circle().fill(active ? theme.accent.opacity(hover.isHovering ? 1 : 0.92) : Color.white.opacity(0.1))
                if running {
                    RoundedRectangle(cornerRadius: 2.5).fill(theme.onAccent).frame(width: 10, height: 10)
                } else {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(active ? theme.onAccent : Color.white.opacity(0.35))
                }
            }
            .frame(width: 30, height: 30)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!active)
        .onHover { hover.isHovering = $0 }
        .help(running ? "Stop" : "Send")
        .animation(.easeOut(duration: 0.15), value: running)
        .animation(.easeOut(duration: 0.15), value: active)
    }
}

/// Shown in place of the input until a default agent is chosen.
private struct ChooseAgentPrompt: View {
    @Environment(\.notchTheme) private var theme
    let openSettings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("No coding agent found")
                    .font(.system(size: 13, weight: .semibold))
                Text("Install Claude Code or Codex, or turn one back on in Settings.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 8)
            Button(action: openSettings) {
                Text("Open Settings")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 12)
                    .frame(height: 28)
                    .background(Capsule().fill(.white.opacity(0.92)))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: NotchViewModel.Layout.inputHeight + 8)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(theme.surface))
        .overlay(GrainOverlay(opacity: 0.08).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous)))
    }
}

/// "“screenshot.png” attached": a short-lived confirmation above the input.
private struct NoticePill: View {
    @Environment(\.notchTheme) private var theme
    let notice: ChatController.Notice

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: notice.kind == .success ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(notice.kind == .success ? Color.green : Color(red: 1.0, green: 0.76, blue: 0.28))
            Text(notice.text)
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(Capsule().fill(theme.raised))
        .overlay(Capsule().strokeBorder(theme.hairline))
    }
}

/// Shown over the open notch while files are dragged onto it.
private struct DropHint: View {
    @Environment(\.notchTheme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(theme.accent.opacity(0.12))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(theme.accent.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            )
            .overlay {
                Label("Drop to attach", systemImage: "paperclip")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
            }
            .allowsHitTesting(false)
    }
}

/// Auto-approve, in the input bar: off, agents ask before running tools; on (lit, labelled
/// "Auto"), they don't. The same switch as in Settings.
private struct AutoApproveButton: View {
    @Environment(\.notchTheme) private var theme
    @Bindable var settings: NotchSettings
    @StateObject private var hover = HoverState()

    var body: some View {
        let on = settings.autoApprove
        Button {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { settings.autoApprove.toggle() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: on ? "bolt.shield.fill" : "bolt.shield")
                    .font(.system(size: 14, weight: .medium))
                if on {
                    Text("Auto")
                        .font(.system(size: 11, weight: .semibold))
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }
            .foregroundStyle(on ? theme.accent : Color.white.opacity(hover.isHovering ? 0.95 : 0.6))
            .padding(.horizontal, on ? 8 : 4)
            .frame(height: 26)
            .background(Capsule().fill(on ? theme.accent.opacity(0.16) : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .help(on ? "Auto-approve is on: agents run tools and edit files without asking. Click to turn it off."
                 : "Auto-approve: let agents run tools and edit files without asking")
    }
}

/// The mic, for Perch's own voice input: a mic at rest; while listening, bars that follow your voice
/// in the theme's accent. Click again (or pause) to stop.
private struct VoiceButton: View {
    @Environment(\.notchTheme) private var theme
    let voice: VoiceInput
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        let listening = voice.isListening
        Button(action: action) {
            ZStack {
                if listening {
                    HStack(spacing: 2) {
                        ForEach(0..<4, id: \.self) { bar in
                            Capsule()
                                .fill(theme.accent)
                                .frame(width: 2.5, height: 4 + CGFloat(voice.level) * Self.shape[bar] * 12)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(theme.accent.opacity(0.18)))
                    .animation(.easeOut(duration: 0.08), value: voice.level)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else {
                    Image(systemName: "mic")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(.white.opacity(hover.isHovering ? 0.95 : 0.6))
                        .frame(width: 24, height: 24)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .animation(.spring(response: 0.25, dampingFraction: 0.8), value: listening)
        .help(listening ? "Stop listening" : "Talk to the agent")
        .accessibilityLabel(listening ? "Stop listening" : "Voice input")
    }

    /// Each bar's share of the level, so they don't move as one.
    private static let shape: [CGFloat] = [0.55, 1, 0.8, 0.45]
}

/// The call under way: whose turn it is, a way to take the floor, and a way to hang up.
private struct CallBar: View {
    @Environment(\.notchTheme) private var theme
    let stage: CallFlow.Stage
    let level: Float
    let talk: () -> Void
    let end: () -> Void
    @StateObject private var hover = HoverState()

    private static let red = Color(red: 0.96, green: 0.33, blue: 0.31)

    private var symbol: String {
        switch stage {
        case .listening: "waveform"
        case .working: "ellipsis"
        case .speaking: "speaker.wave.2.fill"
        case .onHold: "pause.fill"
        }
    }

    private var title: String {
        switch stage {
        case .listening: "Listening…"
        case .working: "Working…"
        case .speaking: "Speaking"
        case .onHold: "On hold"
        }
    }

    /// What a click on the bar does, if anything.
    private var hint: String? {
        switch stage {
        case .listening: "Click to send now"
        case .working: nil
        case .speaking: "Click to interrupt"
        case .onHold: "Click to talk"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            Button(action: talk) {
                HStack(spacing: 8) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .frame(width: 18)
                        // The waveform swells with your voice while it listens.
                        .scaleEffect(stage == .listening ? 1 + CGFloat(level) * 0.35 : 1)
                        .animation(.easeOut(duration: 0.08), value: level)
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    if let hint {
                        Text(hint)
                            .font(.system(size: 11))
                            .foregroundStyle(hover.isHovering ? theme.secondaryText : theme.tertiaryText)
                    }
                    Spacer(minLength: 8)
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(hint == nil)
            .onHover { hover.isHovering = $0 }

            Button(action: end) {
                Label("End", systemImage: "phone.down.fill")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(Capsule().fill(Self.red))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("End the call")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.accent.opacity(0.3)))
        .animation(.smooth(duration: 0.2), value: stage)
    }
}

/// Shown when the mic can't listen: what's missing, and a way to fix it.
private struct VoiceProblem: View {
    @Environment(\.notchTheme) private var theme
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "mic.slash").foregroundStyle(Color(red: 1.0, green: 0.76, blue: 0.28))
            Text(text)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(2)
            Spacer(minLength: 6)
            Button("Open Settings") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") {
                    NSWorkspace.shared.open(url)
                }
            }
            .buttonStyle(.plain)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(theme.accent)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.tertiaryText)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.surface))
    }
}
