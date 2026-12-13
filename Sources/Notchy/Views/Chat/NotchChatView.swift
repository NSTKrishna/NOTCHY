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

            if model.page != .chat, let agent = chat.agent {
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
        .dropDestination(for: URL.self) { urls, _ in
            guard chat.agent != nil else { return false }
            chat.attach(urls)
            model.showChat()
            return true
        } isTargeted: { targeted in
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { model.isDropTargeted = targeted }
        }
        // A header picker, as a card over the content (which dims behind it).
        .overlay(alignment: .topLeading) {
            if let dropdown = model.dropdown, let agent = chat.agent {
                ZStack(alignment: .topLeading) {
                    Rectangle()
                        .fill(Color.black.opacity(0.5))
                        .padding(.top, model.headerHeight)
                        .contentShape(Rectangle())
                        .onTapGesture { model.closeDropdown() }
                    Group {
                        switch dropdown {
                        case .model: ModelPickerCard(chat: chat, agent: agent, close: model.closeDropdown)
                        case .folder: FolderPickerCard(chat: chat, close: model.closeDropdown)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        withAnimation(NotchMotion.resize) { model.dropdownHeight = height }
                        model.onShapeChange?()
                    }
                    .padding(.top, model.headerHeight + 4)
                    .padding(.leading, 30)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.92, anchor: .topLeading).combined(with: .opacity)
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
                    .frame(height: model.visibleTranscriptHeight)
                    .padding(.top, NotchViewModel.Layout.sectionSpacing - 4)
            }

            Group {
                if chat.agent == nil {
                    ChooseAgentPrompt(openSettings: openSettings)
                } else {
                    Composer(chat: chat, dismiss: dismiss)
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
                    AgentSwitcher(chat: chat, agent: agent)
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
                    Text("NOTCHY")
                        .font(.system(size: 15, weight: .semibold, design: .serif))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Color.clear.frame(width: model.geometry.closedSize.width + 4) // Camera housing.

            HStack(spacing: 7) {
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
                CircleMenuButton(systemImage: "ellipsis", help: "More") {
                    Button("History    ⌥A") { model.toggle(.history(folder: nil)) }
                    Button("Folders    ⌥B") { model.toggle(.folders) }
                    Divider()
                    Button("Choose Project Folder…") { chat.chooseProjectFolder() }
                    Button("Settings…", action: openSettings)
                    Button("Quit NOTCHY") { NSApp.terminate(nil) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.top, 2)
    }
}

/// The agent's logo, which opens a menu to switch agents when there's more than one. By default
/// the notch follows whichever agent is most active; picking one sticks until "Automatic".
private struct AgentSwitcher: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let agent: DetectedAgent
    @StateObject private var hover = HoverState()

    var body: some View {
        let agents = chat.availableAgents
        Menu {
            Button {
                chat.switchAgent(to: nil)
            } label: {
                Text(chat.pickedAgentID == nil ? "✓ Automatic" : "Automatic")
                Text("Follows the agent you're using")
            }
            Divider()
            ForEach(agents) { option in
                Button {
                    chat.switchAgent(to: option)
                } label: {
                    Text((chat.pickedAgentID == option.id ? "✓ " : "") + option.definition.name)
                    Text(chat.isRunning(option) ? "Running now" : "Not running")
                }
            }
        } label: {
            HStack(spacing: 3) {
                AgentIcon(agent: agent, size: 20)
                    .modifier(Breathing(active: chat.isRunning))
                if agents.count > 1 {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 7, weight: .bold))
                        .foregroundStyle(theme.primaryText.opacity(hover.isHovering ? 0.9 : 0.45))
                }
            }
            .padding(3)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hover.isHovering ? theme.accent.opacity(0.2) : .clear))
            .contentShape(Rectangle())
            .onHover { hover.isHovering = $0 }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(agents.count < 2)
        .help(agents.count > 1 ? "\(agent.definition.name): switch agent" : agent.definition.name)
    }
}




/// A gentle pulse while the agent works.
private struct Breathing: ViewModifier {
    let active: Bool

    func body(content: Content) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { context in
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
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let request = chat.currentApprovals.first {
                ApprovalCard(request: request, position: 1, total: chat.currentApprovals.count, chat: chat)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            } else if let elsewhere = chat.pendingApprovals.first {
                OtherSessionApprovals(count: chat.pendingApprovals.count) { chat.showConversation(for: elsewhere) }
            }
            if let notice = chat.notice {
                NoticePill(notice: notice)
                    .transition(.asymmetric(insertion: .scale(scale: 0.92, anchor: .bottomLeading).combined(with: .opacity),
                                            removal: .opacity))
            }
            if !chat.attachments.isEmpty {
                FlowLayout {
                    ForEach(chat.attachments, id: \.self) { url in
                        FileChip(url: url) { chat.removeAttachment(url) }
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surface))
                .overlay(GrainOverlay(opacity: 0.05).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
            }
            InputBar(chat: chat, dismiss: dismiss)
        }
    }
}

private struct InputBar: View {
    @Environment(\.notchTheme) private var theme
    let chat: ChatController
    let dismiss: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            TextField("Ask anything…", text: Binding(get: { chat.draft }, set: { chat.draft = $0 }), axis: .vertical)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .lineLimit(1...5)
                .focused($focused)
                .onSubmit { chat.send() }
                .onExitCommand(perform: dismiss)
                .padding(.vertical, 13)
                .frame(maxWidth: .infinity, alignment: .leading)

            BareIconButton(systemImage: "mic", help: "Dictate") {
                focused = true
                DispatchQueue.main.async {
                    NSApp.sendAction(Selector(("startDictation:")), to: nil, from: nil)
                }
            }
            BareIconButton(systemImage: "plus", help: "Attach files") { chat.chooseAttachments() }
            SendButton(chat: chat)
                .padding(.leading, 2)
        }
        .padding(.leading, 16)
        .padding(.trailing, 8)
        .frame(minHeight: NotchViewModel.Layout.inputHeight)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(theme.surface))
        .overlay(GrainOverlay(opacity: 0.08).clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous)))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(theme.hairline))
        .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        .onTapGesture { focused = true }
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
