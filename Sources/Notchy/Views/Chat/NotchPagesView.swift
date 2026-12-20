import SwiftUI
import NotchyCore

/// The dock's Chats and Folders pages: the agent's past sessions, and the folders it has worked in.
/// The dock's tabs above say which one this is.
struct NotchPageView: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let agent: DetectedAgent

    private var chat: ChatController { model.chat }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if case let .history(folder?) = model.page {
                filterRow(folder: folder)
            }

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 2) {
                    switch model.page {
                    case let .history(folder):
                        if folder == nil { WorkingNow(model: model).padding(.bottom, 6) }
                        HistoryList(model: model, agent: agent, folder: folder)
                    case .folders: FolderList(model: model, agent: agent)
                    case .liveSession: EmptyView()
                    }
                }
                .padding(.bottom, PageFade.height)
            }
            .frame(maxHeight: .infinity)
            .mask(PageFade())
        }
        // The agent can be switched with the list in view, so each one's sessions are read as it's shown.
        .onChange(of: agent.id, initial: true) { chat.library.refresh(agent) }
        // One that finishes moves down into the list.
        .onChange(of: chat.workingCount) { chat.library.refresh(agent) }
    }

    /// Filtered to one folder: which, and a way to see everything.
    private func filterRow(folder: String) -> some View {
        let name = (folder as NSString).lastPathComponent
        return HStack(spacing: 8) {
            Button {
                model.show(.history(folder: nil))
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "folder").font(.system(size: 9))
                    Text(name).lineLimit(1).truncationMode(.middle)
                    Image(systemName: "xmark").font(.system(size: 7, weight: .bold))
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.primaryText.opacity(0.8))
                .padding(.horizontal, 9)
                .frame(height: 24)
                .background(Capsule().fill(theme.accent.opacity(0.18)))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help("Show all sessions")
            .accessibilityLabel(Text("Sessions in \(name). Show all sessions"))

            Spacer(minLength: 0)

            if chat.library.loading.contains(agent.id) {
                ProgressView().controlSize(.mini)
            }
        }
        .padding(.leading, 10)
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

/// A folder's name, unless a program made it up: tools that run agents name theirs by a code, which
/// tells nobody anything.
private func readableFolderName(_ path: String) -> String? {
    let name = (path as NSString).lastPathComponent
    return UUID(uuidString: name) == nil ? name : nil
}

/// Past sessions, newest first. Choosing one opens it in the chat, ready to continue.
private struct HistoryList: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let agent: DetectedAgent
    let folder: String?

    var body: some View {
        // Ones at work are above, under "Working now".
        let working = folder == nil ? model.chat.workingSessionIDs.union(model.chat.live.working.map(\.id)) : []
        let sessions = model.chat.library.sessions(for: agent.id, in: folder).filter { !working.contains($0.id) }
        if sessions.isEmpty {
            if working.isEmpty {
                EmptyPageMessage(text: model.chat.library.loading.contains(agent.id)
                                 ? "Reading \(agent.definition.name)'s chats…"
                                 : "No \(agent.definition.name) chats yet.")
            }
        } else {
            if model.chat.workingCount > 0, folder == nil { SectionLabel(text: "Earlier").padding(.bottom, 2) }
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(sessions) { session in
                    let hasDraft = model.chat.hasDraft(sessionID: session.id)
                    PageRow(
                        title: session.title,
                        detail: [hasDraft ? "Unsent draft" : nil,
                                 folder == nil ? session.workingDirectory.flatMap(readableFolderName) : nil,
                                 session.updated.formatted(.relative(presentation: .named))]
                            .compactMap { $0 }.joined(separator: " · "),
                        systemImage: hasDraft ? "pencil.line" : "bubble.left",
                        isCurrent: model.chat.currentSessionID == session.id
                    ) {
                        model.chat.openSession(session)
                        model.openChat()
                    }
                    .help(session.workingDirectory ?? session.title)
                }
            }
        }
    }
}

/// Folders the agent has worked in. Choosing one makes it the project; the count opens its sessions.
private struct FolderList: View {
    @Environment(\.notchTheme) private var theme
    let model: SideDockModel
    let agent: DetectedAgent

    var body: some View {
        let folders = model.chat.library.folders(for: agent.id).filter { readableFolderName($0.path) != nil }
        // Anywhere else on the Mac.
        PageRow(title: "Choose Folder…", detail: "Start a chat in any folder", systemImage: "folder.badge.plus") {
            if model.chat.chooseProjectFolder() { model.openChat() }
        }
        if folders.isEmpty {
            EmptyPageMessage(text: model.chat.library.loading.contains(agent.id)
                             ? "Reading \(agent.definition.name)'s chats…"
                             : "Folders you chat in show up here.")
        } else {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(folders) { folder in
                    PageRow(
                        title: folder.name,
                        detail: ExecutableSearchPath.abbreviatingHome((folder.path as NSString).deletingLastPathComponent,
                                                                     home: NSHomeDirectory())
                            + " · " + folder.lastUsed.formatted(.relative(presentation: .named)),
                        systemImage: "folder",
                        isCurrent: model.chat.projectFolder.standardizedFileURL.path == folder.path,
                        trailing: AnyView(SessionCountButton(count: folder.sessionCount) {
                            model.show(.history(folder: folder.path))
                        })
                    ) {
                        model.chat.setProjectFolder(URL(fileURLWithPath: folder.path, isDirectory: true))
                        model.openChat()
                    }
                    .help(folder.path)
                }
            }
        }
    }
}

private struct PageRow: View {
    @Environment(\.notchTheme) private var theme
    let title: String
    let detail: String
    let systemImage: String
    var isCurrent = false
    var trailing: AnyView?
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 10) {
                    Image(systemName: systemImage)
                        .font(.system(size: 12))
                        .foregroundStyle(isCurrent ? theme.accent : theme.secondaryText)
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)
                        Text(detail)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer(minLength: 0)
                }
                // Inside the button: the whole row that lights up can be clicked.
                .padding(.leading, 10)
                .padding(.trailing, trailing == nil ? 10 : 0)
                .padding(.vertical, 7)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if let trailing { trailing.padding(.trailing, 10) }
        }
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(hover.isHovering ? theme.accent.opacity(0.14) : (isCurrent ? theme.raised : .clear)))
        .onHover { hover.isHovering = $0 }
    }
}

private struct SessionCountButton: View {
    @Environment(\.notchTheme) private var theme
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Text("\(count)")
                Image(systemName: "bubble.left").font(.system(size: 9))
                Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
            }
            .font(.system(size: 11, weight: .medium))
            .fixedSize()
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(Capsule().fill(theme.raised))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Sessions in this folder")
        .accessibilityLabel(Text("\(count) sessions in this folder"))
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
