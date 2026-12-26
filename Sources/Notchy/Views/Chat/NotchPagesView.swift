import AppKit
import SwiftUI
import NotchyCore

/// The dock's Chats and Folders pages: the agent's past sessions by day, and the folders it has
/// worked in, each with its own. The dock's tabs above say which one this is.
struct NotchPageView: View {
    let model: SideDockModel
    let agent: DetectedAgent

    private var chat: ChatController { model.chat }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 2) {
                switch model.page {
                case .chats: ChatsPage(model: model, agent: agent)
                case .folders: FoldersPage(model: model, agent: agent)
                case .liveSession: EmptyView()
                }
            }
            .padding(.bottom, PageFade.height)
        }
        .frame(maxHeight: .infinity)
        .mask(PageFade())
        // The agent can be switched with the list in view, so each one's sessions are read as it's shown.
        .onChange(of: agent.id, initial: true) { chat.library.refresh(agent) }
        // One that finishes moves down into the list.
        .onChange(of: chat.workingCount) { chat.library.refresh(agent) }
    }
}

/// Fades a page's list out at the bottom edge. Lists leave `height` of room under their last row,
/// so it can scroll clear of the fade.
struct PageFade: View {
    static let height: CGFloat = 24

    var body: some View {
        VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: Self.height)
        }
    }
}

// MARK: - Search

/// Narrows the list below it to what is typed. Return opens the first chat found; Escape clears it,
/// then puts the dock away.
struct DockSearchField: View {
    @Environment(\.notchTheme) private var theme
    @Bindable var model: SideDockModel
    let agent: DetectedAgent
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            TextField("", text: $model.query, prompt: Text(model.page == .folders ? "Search folders and chats" : "Search chats")
                .foregroundStyle(theme.tertiaryText))
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(theme.primaryText)
                .onSubmit(openFirst)
                .onExitCommand {
                    if model.query.isEmpty { model.onDismiss?() } else { model.query = "" }
                }
            if !model.query.isEmpty {
                Button { model.query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.tertiaryText)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear")
                .accessibilityLabel("Clear the search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(hover.isHovering ? 0.1 : 0.06)))
        .onHover { hover.isHovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hover.isHovering)
    }

    private func openFirst() {
        guard !model.query.isEmpty, let first = model.found(for: agent).first else { return }
        model.chat.openSession(first)
        model.openChat()
    }
}

private extension SideDockModel {
    /// The agent's chats that match the search (all of them without one): the user's own, newest
    /// first, then the ones other tools started.
    func found(for agent: DetectedAgent) -> [AgentSessionSummary] {
        let found = ChatList.matching(chat.library.sessions(for: agent.id), query, home: NSHomeDirectory())
        return found.filter { !ChatList.isFromTool($0) } + found.filter(ChatList.isFromTool)
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
}

// MARK: - Chats

/// Working now, then past sessions by day. Choosing one opens it in the notch, ready to continue.
private struct ChatsPage: View {
    let model: SideDockModel
    let agent: DetectedAgent

    private static let toolsRow = "tools"

    var body: some View {
        // Ones at work are on top, under "Working now".
        let working = model.isSearching ? [] : model.chat.workingSessionIDs.union(model.chat.live.working.map(\.id))
        let chats = model.found(for: agent).filter { !working.contains($0.id) }
        let own = chats.filter { !ChatList.isFromTool($0) }, tools = chats.filter(ChatList.isFromTool)

        if !model.isSearching { WorkingNow(model: model).padding(.bottom, 4) }
        if chats.isEmpty, working.isEmpty {
            EmptyPageMessage(text: model.chat.library.loading.contains(agent.id) ? "Reading \(agent.definition.name)'s chats…"
                             : model.isSearching ? "No chat matches “\(model.query)”."
                             : "No \(agent.definition.name) chats yet.")
        }
        // The day's name stays in view while its chats scroll under it.
        LazyVStack(alignment: .leading, spacing: 1, pinnedViews: .sectionHeaders) {
            ForEach(ChatList.sections(own)) { section in
                Section {
                    ForEach(section.items) { ChatItemRow(model: model, item: $0) }
                } header: {
                    DayLabel(text: section.title)
                }
            }
            if !tools.isEmpty {
                // Found by a search, they show at once; otherwise they stay folded away.
                let isOpen = model.isSearching || model.unfolded.contains(Self.toolsRow)
                Section {
                    if isOpen { ForEach(ChatList.toolItems(tools)) { ChatItemRow(model: model, item: $0) } }
                } header: {
                    ToolsHeader(count: tools.count, isOpen: isOpen) { model.toggle(Self.toolsRow) }
                        .disabled(model.isSearching)
                }
            }
        }
    }
}

private struct DayLabel: View {
    let text: String

    var body: some View {
        SectionLabel(text: text)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Folds away the sessions other tools ran: their folders are temporary, and there can be hundreds.
private struct ToolsHeader: View {
    @Environment(\.notchTheme) private var theme
    let count: Int
    let isOpen: Bool
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text("Started by other tools")
                Text("\(count)").monospacedDigit().foregroundStyle(theme.tertiaryText.opacity(0.7))
                Spacer(minLength: 4)
                Chevron(isOpen: isOpen)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(hover.isHovering ? theme.primaryText : theme.tertiaryText)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.black)
        .onHover { hover.isHovering = $0 }
        .help("Sessions run in temporary folders by other apps and scripts")
        .accessibilityValue(isOpen ? "Shown" : "Hidden")
    }
}

/// One line of the Chats list: a chat, or a stack of alike ones that unfolds.
private struct ChatItemRow: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let item: ChatList.Item

    var body: some View {
        switch item {
        case let .chat(chat): ChatRow(model: model, session: chat)
        case let .stack(id, chats):
            let isOpen = model.unfolded.contains(id)
            DockRow(title: chats[0].title, place: ChatRow.place(of: chats[0]), time: ChatList.time(chats[0].updated),
                    isCurrent: !isOpen && chats.contains { $0.id == model.chat.currentSessionID },
                    action: { model.toggle(id) }) {
                HStack(spacing: 5) {
                    Text("\(chats.count)").monospacedDigit()
                    Chevron(isOpen: isOpen)
                }
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
                .padding(.horizontal, 7)
                .frame(height: 20)
                .background(Capsule().fill(theme.raised))
            }
            .accessibilityLabel("\(chats[0].title), \(chats.count) chats")
            .accessibilityValue(isOpen ? "Shown" : "Hidden")
            if isOpen {
                Nested {
                    ForEach(chats) { ChatRow(model: model, session: $0, isNested: true) }
                }
            }
        }
    }
}

/// A past session.
private struct ChatRow: View {
    let model: SideDockModel
    let session: AgentSessionSummary
    /// Under its folder or its stack, which already says where it is.
    var isNested = false

    /// The folder it's in, unless that would tell nobody anything.
    static func place(of session: AgentSessionSummary) -> String? {
        guard let folder = session.workingDirectory, !ChatList.isFromTool(session) else { return nil }
        return ChatList.folderName(folder, home: NSHomeDirectory())
    }

    var body: some View {
        DockRow(title: session.title, place: isNested ? nil : Self.place(of: session), time: ChatList.time(session.updated),
                isDraft: model.chat.hasDraft(sessionID: session.id),
                isCurrent: model.chat.currentSessionID == session.id, action: open) { EmptyView() }
            .help(session.title + (session.workingDirectory.map { "\n" + shortPath($0) } ?? ""))
            .contextMenu {
                Button("Open", action: open)
                if let folder = session.workingDirectory, FileManager.default.fileExists(atPath: folder) {
                    FolderActions(model: model, path: folder)
                }
            }
    }

    private func open() {
        model.chat.openSession(session)
        model.openChat()
    }
}

// MARK: - Folders

/// Folders the agent has worked in, most recent first. One unfolds to show its chats; its + starts a
/// new one there.
private struct FoldersPage: View {
    let model: SideDockModel
    let agent: DetectedAgent

    var body: some View {
        let own = model.chat.library.sessions(for: agent.id).filter { !ChatList.isFromTool($0) }
        let folders = AgentFolderSummary.group(ChatList.matching(own, model.query, home: NSHomeDirectory()))
        if !model.isSearching {
            NewFolderRow {
                if model.chat.chooseProjectFolder() { model.openChat() }
            }
            .padding(.bottom, 4)
        }
        if folders.isEmpty {
            EmptyPageMessage(text: model.chat.library.loading.contains(agent.id) ? "Reading \(agent.definition.name)'s chats…"
                             : model.isSearching ? "Nothing matches “\(model.query)”."
                             : "Folders you chat in show up here.")
        } else {
            let names = Dictionary(grouping: folders, by: \.name)
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(folders) { folder in
                    FolderRow(model: model, folder: folder,
                              chats: own.filter { $0.workingDirectory == folder.path },
                              showsPath: (names[folder.name]?.count ?? 0) > 1)
                }
            }
        }
    }
}

private struct FolderRow: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let folder: AgentFolderSummary
    let chats: [AgentSessionSummary]
    /// Another folder has the same name.
    let showsPath: Bool

    /// Chats shown before "Show all".
    private static let few = 5

    var body: some View {
        let row = SideDockModel.folderRow(folder.path), all = SideDockModel.allOfFolder(folder.path)
        let found = ChatList.matching(chats, model.query, home: NSHomeDirectory())
        // A search that found only some of its chats shows them; one that found the folder needn't.
        let isOpen = model.unfolded.contains(row) || (model.isSearching && found.count < chats.count)
        let shown = model.unfolded.contains(all) || found.count <= Self.few + 1 ? found : Array(found.prefix(Self.few))
        let exists = FileManager.default.fileExists(atPath: folder.path)

        FolderHeader(name: ChatList.folderName(folder.path, home: NSHomeDirectory()),
                     detail: exists ? (showsPath ? shortPath((folder.path as NSString).deletingLastPathComponent) : nil) : "No longer there",
                     count: found.count, isOpen: isOpen,
                     isCurrent: model.chat.projectFolder.standardizedFileURL.path == folder.path,
                     newChat: exists ? { model.newChat(in: folder.path) } : nil) { model.toggle(row) }
            .help(shortPath(folder.path))
            .contextMenu { if exists { FolderActions(model: model, path: folder.path) } }
        if isOpen {
            Nested {
                ForEach(shown) { ChatRow(model: model, session: $0, isNested: true) }
                if shown.count < found.count {
                    Button { model.toggle(all) } label: {
                        Text("Show all \(found.count)")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 10)
                            .frame(height: 26)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 4)
        }
    }
}

private struct FolderHeader: View {
    @Environment(\.notchTheme) private var theme
    let name: String
    let detail: String?
    let count: Int
    let isOpen: Bool
    let isCurrent: Bool
    let newChat: (() -> Void)?
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 4) {
            Button(action: action) {
                HStack(spacing: 9) {
                    Chevron(isOpen: isOpen).foregroundStyle(theme.tertiaryText).frame(width: 9)
                    Image(systemName: isOpen ? "folder.fill" : "folder")
                        .font(.system(size: 12.5))
                        .foregroundStyle(isCurrent ? theme.accent : theme.secondaryText)
                        .frame(width: 18)
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                    if let detail {
                        Text(detail).font(.system(size: 11)).foregroundStyle(theme.tertiaryText).truncationMode(.middle)
                    }
                    Spacer(minLength: 4)
                    Text("\(count)")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(theme.tertiaryText)
                }
                .lineLimit(1)
                .padding(.leading, 10)
                .frame(height: 36)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(name), \(count) \(count == 1 ? "chat" : "chats")")
            .accessibilityValue(isOpen ? "Shown" : "Hidden")
            Group {
                if let newChat {
                    CircleIconButton(systemImage: "plus", help: "New chat in \(name)", size: 24, action: newChat)
                } else {
                    Color.clear
                }
            }
            .frame(width: 24, height: 24)
            .padding(.trailing, 6)
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(hover.isHovering ? theme.accent.opacity(0.14) : .clear))
        .onHover { hover.isHovering = $0 }
    }
}

/// Starts a chat in any other folder on the Mac.
private struct NewFolderRow: View {
    @Environment(\.notchTheme) private var theme
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            Label("New chat in another folder…", systemImage: "folder.badge.plus")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.primaryText.opacity(0.85))
                .frame(maxWidth: .infinity, minHeight: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(hover.isHovering ? theme.accent.opacity(0.2) : Color.white.opacity(0.06)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
    }
}

private struct FolderActions: View {
    let model: SideDockModel
    let path: String

    var body: some View {
        Button("New Chat in “\(ChatList.folderName(path, home: NSHomeDirectory()))”") { model.newChat(in: path) }
        Button("Show in Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path, isDirectory: true)])
        }
    }
}

private extension SideDockModel {
    func newChat(in folder: String) {
        chat.setProjectFolder(URL(fileURLWithPath: folder, isDirectory: true))
        openChat()
    }
}

// MARK: - Rows

private func shortPath(_ path: String) -> String {
    ExecutableSearchPath.abbreviatingHome(path, home: NSHomeDirectory())
}

/// A line of a list: the title, where it is under it, and when at the right, so the times line up.
private struct DockRow<Trailing: View>: View {
    @Environment(\.notchTheme) private var theme
    let title: String
    let place: String?
    let time: String
    var isDraft = false
    var isCurrent = false
    let action: () -> Void
    @ViewBuilder let trailing: () -> Trailing
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13, weight: isCurrent ? .semibold : .medium))
                        .foregroundStyle(theme.primaryText)
                    if isDraft || place != nil {
                        HStack(spacing: 4) {
                            if isDraft { Text("Unsent draft").foregroundStyle(theme.accent) }
                            if let place {
                                Image(systemName: "folder").font(.system(size: 9))
                                Text(place).truncationMode(.middle)
                            }
                        }
                        .font(.system(size: 11))
                        .foregroundStyle(theme.tertiaryText)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                trailing()
                Text(time)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(theme.tertiaryText)
                    .fixedSize()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            // The chat on screen in the notch.
            .overlay(alignment: .leading) {
                if isCurrent { Capsule().fill(theme.accent).frame(width: 3).padding(.vertical, 9) }
            }
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hover.isHovering ? theme.accent.opacity(0.14) : (isCurrent ? theme.raised : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover.isHovering = $0 }
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }
}

/// What an unfolded row holds, set in under it along a line.
private struct Nested<Content: View>: View {
    @Environment(\.notchTheme) private var theme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 1) { content() }
            .padding(.leading, 8)
            .overlay(alignment: .leading) { Rectangle().fill(theme.hairline).frame(width: 1) }
            .padding(.leading, 14)
    }
}

private struct Chevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8, weight: .bold))
            .rotationEffect(.degrees(isOpen ? 90 : 0))
    }
}

private struct EmptyPageMessage: View {
    @Environment(\.notchTheme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 56)
    }
}
