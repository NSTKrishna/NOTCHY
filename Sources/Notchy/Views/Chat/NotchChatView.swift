import AppKit
import SwiftUI
import NotchyCore

/// The open notch: header beside the camera housing, the conversation, and the input.
struct NotchChatView: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
    let openSettings: () -> Void
    let dismiss: () -> Void

    private var chat: ChatController { model.chat }

    var body: some View {
        VStack(spacing: 0) {
            ChatHeader(model: model, openSettings: openSettings)
                .frame(height: model.headerHeight)

            if model.page.isLive {
                LivePageView(model: model)
                    .padding(.top, 2)
                    .transition(.notchPage)
                    .id("live")
            } else if model.page != .chat, let agent = chat.agent {
                // One view for both pages, so switching between them swaps only the list.
                NotchPageView(model: model, agent: agent)
                    .padding(.top, 2)
                    .transition(.notchPage)
                    .id("pages")
            } else {
                chatBody
                    .transition(.notchPage)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, NotchViewModel.Layout.horizontalPadding)
        .foregroundStyle(theme.primaryText)
        // A header picker, as a card over the content (which dims behind it).
        .overlay(alignment: .topLeading) {
            if let dropdown = model.dropdown, dropdown == .more || chat.agent != nil {
                let anchor: UnitPoint = dropdown == .more ? .topTrailing : .topLeading
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.black.opacity(0.5))
                        .padding(.top, model.headerHeight)
                        .contentShape(Rectangle())
                        .onTapGesture { model.closeDropdown() }
                    Group {
                        switch (dropdown, chat.agent) {
                        case (.more, _): MoreMenuCard(model: model, openSettings: openSettings)
                        case (.agent, _): AgentPickerCard(chat: chat, close: model.closeDropdown)
                        case let (.model, agent?): ModelPickerCard(chat: chat, agent: agent, close: model.closeDropdown)
                        case (.folder, _): FolderPickerCard(chat: chat, close: model.closeDropdown)
                        default: EmptyView()
                        }
                    }
                    // Its own height, whatever room the notch has now, so the notch can grow to fit it.
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        withAnimation(NotchMotion.resize) { model.dropdownHeight = height }
                        model.onShapeChange?()
                    }
                    .padding(.top, model.headerHeight + 4)
                    // Under the control that opened it: the logo for the agent card, past it for
                    // model and folder.
                    .padding(.leading, dropdown == .agent ? NotchViewModel.Layout.horizontalPadding
                             : (dropdown == .model || dropdown == .folder ? 30 : 0))
                    .padding(.trailing, dropdown == .more ? NotchViewModel.Layout.horizontalPadding : 0)
                    .frame(maxWidth: .infinity, alignment: dropdown == .more ? .trailing : .leading)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92, anchor: anchor).combined(with: .opacity)
                            .animation(.spring(response: 0.3, dampingFraction: 0.82)),
                        removal: .opacity.animation(.easeOut(duration: 0.12))))
                }
                .transition(.opacity)
            }
        }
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
                if chat.agent == nil {
                    ChooseAgentPrompt(openSettings: openSettings)
                } else {
                    Composer(chat: chat, settings: model.settings, dismiss: dismiss)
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

/// Left: the agent switcher (its logo), model and project folder.
/// Right: new chat, History (⌥A), Folders (⌥B), more.
private struct ChatHeader: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
    let openSettings: () -> Void

    private var chat: ChatController { model.chat }

    var body: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                if let agent = chat.agent {
                    AgentSwitcher(model: model, agent: agent)
                    HeaderChip(title: chat.modelLabel(for: agent),
                               detail: chat.effort(for: agent).map { "· " + AgentModels.effortName($0) },
                               isOpen: model.dropdown == .model, maxTitleWidth: 96) {
                        model.toggleDropdown(.model)
                    }
                    .help("Model and effort")
                    ViewThatFits(in: .horizontal) {
                        HeaderChip(systemImage: "folder", title: chat.projectFolder.lastPathComponent,
                                   isOpen: model.dropdown == .folder, maxTitleWidth: 90) {
                            model.toggleDropdown(.folder)
                        }
                        HeaderChip(systemImage: "folder", title: "", isOpen: model.dropdown == .folder, maxTitleWidth: 0) {
                            model.toggleDropdown(.folder)
                        }
                    }
                    .help("Working in \(ExecutableSearchPath.abbreviatingHome(chat.projectFolder.path, home: NSHomeDirectory()))")
                } else {
                    StatusOrb(size: 12)
                    Text("Perch")
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: model.geometry.closedSize.width + 4) // Camera housing.

            HStack(spacing: 7) {
                LiveButton(model: model)
                CircleIconButton(systemImage: "square.and.pencil", help: "New chat") {
                    chat.newConversation()
                    model.showChat()
                }
                .disabled(chat.current == nil && model.page == .chat)
                .opacity(chat.current == nil && model.page == .chat ? 0.45 : 1)
                CircleIconButton(systemImage: "clock.arrow.circlepath", help: "History  ⌥A",
                                 isSelected: { if case .history = model.page { true } else { false } }()) {
                    model.toggle(.history(folder: nil))
                }
                .disabled(chat.agent == nil)
                CircleIconButton(systemImage: "folder", help: "Folders  ⌥B", isSelected: model.page == .folders) {
                    model.toggle(.folders)
                }
                .disabled(chat.agent == nil)
                CircleIconButton(systemImage: "ellipsis", help: "More", isSelected: model.dropdown == .more) {
                    model.toggleDropdown(.more)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.top, 2)
    }
}

/// The agent's logo, which opens the agent picker when there's more than one. By default the
/// notch follows whichever agent is most active; picking one sticks until "Automatic".
private struct AgentSwitcher: View {
    @Environment(\.notchTheme) private var theme
    let model: NotchViewModel
    let agent: DetectedAgent
    @StateObject private var hover = HoverState()

    private var chat: ChatController { model.chat }

    var body: some View {
        let canSwitch = chat.availableAgents.count > 1
        let isOpen = model.dropdown == .agent
        Button { model.toggleDropdown(.agent) } label: {
            HStack(spacing: 4) {
                AgentIcon(agent: agent, size: 20)
                    .modifier(Breathing(active: chat.isRunning))
                if canSwitch {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(theme.secondaryText.opacity(hover.isHovering || isOpen ? 1 : 0.7))
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
            }
            .padding(.leading, 3)
            .padding(.trailing, canSwitch ? 7 : 3)
            .frame(height: 26)
            .background(Capsule().fill(isOpen ? theme.accent.opacity(0.22)
                                       : (hover.isHovering ? Color.white.opacity(0.12) : .clear)))
            .overlay(Capsule().strokeBorder(isOpen ? theme.accent.opacity(0.5) : .clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .disabled(!canSwitch)
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isOpen)
        .help(canSwitch ? "\(agent.definition.name): switch agent" : agent.definition.name)
    }
}

/// A gentle pulse while the agent works.
private struct Breathing: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !active)) { context in
            let phase = active ? (sin(context.date.timeIntervalSinceReferenceDate * 3.2) + 1) / 2 : 1
            content
                .opacity(active ? 0.65 + 0.35 * phase : 1)
                .scaleEffect(active ? 0.94 + 0.06 * phase : 1)
        }
    }
}

// MARK: - Composer

/// Attachments (if any) above the input bar.
private struct Composer: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let settings: NotchSettings
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let request = chat.currentApprovals.first {
                ApprovalCard(request: request, position: 1, total: chat.currentApprovals.count, chat: chat, settings: settings)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let elsewhere = chat.pendingApprovals.first {
                OtherSessionApprovals(count: chat.pendingApprovals.count) { chat.showConversation(for: elsewhere) }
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
            // The conversation on screen is a session still running elsewhere: say where it goes.
            if let live = chat.currentOutsideSession {
                LiveTargetLine(session: live)
                    .transition(.opacity)
            }
            InputBar(chat: chat, settings: settings, dismiss: dismiss)
        }
    }
}

private struct InputBar: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let settings: NotchSettings
    let dismiss: () -> Void
    @FocusState private var focused: Bool

    /// The text and the attachment tiles start on the same line.
    private static let inset: CGFloat = 14
    private static let tileSide: CGFloat = 54

    private var placeholder: String {
        if chat.voice.isListening { return "Listening…" }
        if chat.currentOutsideSession != nil { return "Message this session…" }
        return chat.attachments.isEmpty ? "Ask anything…" : "Add a message, or just send"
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
        let running = chat.isRunning
        let active = running || chat.canSend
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
/// "Auto"), they don't. The same switch as in Settings and the ⋯ menu.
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

/// Above the input when the conversation is a session still running elsewhere: where the message goes.
private struct LiveTargetLine: View {
    @Environment(\.notchTheme) private var theme
    let session: LiveSession

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(Color.green).frame(width: 6, height: 6)
            Text("Live in \(session.host ?? "another app")")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.primaryText.opacity(0.9))
            Text("· your message joins this session")
                .font(.system(size: 11.5))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
        }
        .padding(.leading, 4)
    }
}
