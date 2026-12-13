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
            HStack(spacing: 9) {
                if let agent = chat.agent {
                    AgentSwitcher(chat: chat, agent: agent)
                    ModelMenu(chat: chat, agent: agent)
                        .layoutPriority(1)
                    ProjectMenu(chat: chat)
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

/// "Opus 5.5 ⌄": pick the model and how hard it thinks. Changes apply from the next message.
private struct ModelMenu: View {
    let chat: ChatController
    let agent: DetectedAgent

    var body: some View {
        let menu = chat.modelMenu(for: agent)
        let chosenModel = chat.model(for: agent)
        Menu {
            Picker("Model", selection: Binding(
                get: { chosenModel ?? "" },
                set: { chat.setModel($0.isEmpty ? nil : $0, for: agent) }
            )) {
                Text(menu.name(of: menu.defaultModelID).map { "Default (\($0))" } ?? "Default").tag("")
                ForEach(menu.options) { option in
                    Text(option.name).tag(option.id)
                }
            }
            .pickerStyle(.inline)

            let efforts = menu.efforts(for: chosenModel)
            if !efforts.isEmpty {
                Picker("Effort", selection: Binding(
                    get: { chat.effort(for: agent) ?? "" },
                    set: { chat.setEffort($0.isEmpty ? nil : $0, for: agent) }
                )) {
                    Text(menu.defaultEffort.map { "Default (\(AgentModels.effortName($0)))" } ?? "Default").tag("")
                    ForEach(efforts, id: \.self) { effort in
                        Text(AgentModels.effortName(effort)).tag(effort)
                    }
                }
                .pickerStyle(.inline)
            }
        } label: {
            HeaderMenuLabel(text: chat.modelLabel(for: agent))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Model and effort for \(agent.definition.name)")
    }
}

/// The folder the agent works in, with recent folders one click away.
private struct ProjectMenu: View {
    let chat: ChatController

    var body: some View {
        Menu {
            Section("Project folder") {
                ForEach(chat.recentFolders, id: \.self) { folder in
                    Button {
                        chat.setProjectFolder(folder)
                    } label: {
                        Text(folder.lastPathComponent)
                        Text(abbreviate(folder.deletingLastPathComponent().path))
                    }
                }
            }
            Divider()
            Button("Choose Folder…") { chat.chooseProjectFolder() }
        } label: {
            // The whole name when there's room beside the model, otherwise just the icon.
            ViewThatFits(in: .horizontal) {
                HeaderMenuLabel(text: chat.projectFolder.lastPathComponent, systemImage: "folder")
                HeaderMenuLabel(text: chat.projectFolder.lastPathComponent, systemImage: "folder", maxTextWidth: 64)
                HeaderMenuLabel(text: nil, systemImage: "folder")
            }
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Working in \(abbreviate(chat.projectFolder.path))")
    }

    private func abbreviate(_ path: String) -> String {
        ExecutableSearchPath.abbreviatingHome(path, home: NSHomeDirectory())
    }
}

/// Grey text with a small chevron, brightening under the pointer.
private struct HeaderMenuLabel: View {
    let text: String?
    var systemImage: String?
    /// Shortens the text in the middle to fit, when set.
    var maxTextWidth: CGFloat?
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage).font(.system(size: 10, weight: .medium))
            }
            if let text {
                if let maxTextWidth {
                    Text(text)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: maxTextWidth)
                } else {
                    Text(text)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white.opacity(hover.isHovering ? 0.9 : 0.55))
        .contentShape(Rectangle())
        .onHover { hover.isHovering = $0 }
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
            if !chat.attachments.isEmpty {
                FlowLayout {
                    ForEach(chat.attachments, id: \.self) { url in
                        FileChip(url: url) { chat.removeAttachment(url) }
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
