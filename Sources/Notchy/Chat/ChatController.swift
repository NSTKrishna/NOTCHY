import AppKit
import SwiftUI
import Observation
import NotchyCore

/// The notch's conversation with the user's default agent: what's being typed, what's attached,
/// which project the agent works in, and the turns so far.
@MainActor
@Observable
final class ChatController {
    struct Conversation: Identifiable {
        var id = UUID()
        let agentID: String
        let agentName: String
        /// The folder the agent runs in, fixed when the conversation starts.
        let workingDirectory: URL
        /// The agent's own id for the conversation, used to continue it.
        var agentSessionID: String?
        var turns: [AgentTurn] = []
        var updated = Date.now

        var title: String { turns.first?.prompt ?? "New conversation" }
    }

    private(set) var conversations: [Conversation] = []
    private(set) var currentID: UUID?
    var draft = ""
    private(set) var attachments: [URL] = []
    /// Unsent drafts of other conversations (and of the new chat), kept on this Mac.
    private var drafts: DraftStore
    /// A short confirmation to show after attaching ("2 files attached"), cleared after a moment.
    private(set) var notice: Notice?
    /// NOTCHY's own file or folder picker is open; the notch stays open behind it.
    private(set) var isShowingPicker = false

    struct Notice: Equatable {
        enum Kind: Equatable { case success, warning }
        let kind: Kind
        let text: String
        let id = UUID()
    }
    private(set) var projectFolder: URL
    private(set) var recentFolders: [URL]
    /// A reply finished (or failed) while the notch was closed and hasn't been seen yet.
    private(set) var hasUnseenReply = false

    private let store: AgentStore
    let library = SessionLibrary()
    /// The agent the user switched to; `nil` follows whichever agent is most active.
    private(set) var pickedAgentID: String?
    /// Runs the agents: one live session per conversation, any number at once.
    let runtime: SessionManager
    private let defaults: UserDefaults
    private static let folderKey = "projectFolder"
    private static let recentFoldersKey = "recentProjectFolders"
    private static let draftsKey = "drafts"
    private static let modelKey = "modelChoice"
    private static let effortKey = "effortChoice"

    /// The user's model and effort per agent. Absent means "the agent's own default".
    private(set) var modelChoice: [String: String]
    private(set) var effortChoice: [String: String]
    private var modelMenus: [String: AgentModelMenu] = [:]

    init(store: AgentStore, runtime: SessionManager, defaults: UserDefaults = .standard) {
        self.store = store
        self.runtime = runtime
        self.defaults = defaults
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let saved = defaults.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        projectFolder = saved.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? home
        drafts = defaults.data(forKey: Self.draftsKey).flatMap { try? JSONDecoder().decode(DraftStore.self, from: $0) } ?? DraftStore()
        modelChoice = defaults.dictionary(forKey: Self.modelKey) as? [String: String] ?? [:]
        effortChoice = defaults.dictionary(forKey: Self.effortKey) as? [String: String] ?? [:]
        recentFolders = (defaults.stringArray(forKey: Self.recentFoldersKey) ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        // A prompt started in a new chat before NOTCHY last quit is waiting where it was left.
        restoreDraft()
    }

    // MARK: - State for the views

    /// The agent the notch talks to: the open conversation's, else the one the user switched to,
    /// else the most active (running now, or used most recently).
    var agent: DetectedAgent? {
        let available = store.chatCapable
        if let current, let agent = available.first(where: { $0.id == current.agentID }) { return agent }
        if let picked = pickedAgentID, let agent = available.first(where: { $0.id == picked }) { return agent }
        return store.mostActiveAgent
    }

    /// Agents the switcher offers, most active first.
    var availableAgents: [DetectedAgent] { store.chatCapable }

    func isRunning(_ agent: DetectedAgent) -> Bool { store.isRunning(agent) }

    /// Switches the notch to `agent` (or back to following activity when `nil`).
    func switchAgent(to agent: DetectedAgent?) {
        pickedAgentID = agent?.id
        if let current, current.agentID != (agent ?? store.mostActiveAgent)?.id, !isRunning {
            newConversation()
        }
    }

    /// Opens a saved session in the notch, ready to continue.
    func openSession(_ session: AgentSessionSummary) {
        guard !isRunning, let agent = store.chatCapable.first(where: { $0.id == session.agentID }) else { return }
        pickedAgentID = agent.id
        stashDraft()
        defer { restoreDraft() }
        if let existing = conversations.first(where: { $0.agentSessionID == session.id }) {
            currentID = existing.id
            return
        }
        let folder = session.workingDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) }
            .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? projectFolder
        var conversation = Conversation(agentID: agent.id, agentName: agent.definition.name, workingDirectory: folder)
        conversation.agentSessionID = session.id
        conversation.updated = session.updated
        conversations.insert(conversation, at: 0)
        currentID = conversation.id
        let id = conversation.id
        Task {
            let turns = await library.transcript(of: session)
            guard let index = index(of: id), conversations[index].turns.isEmpty else { return }
            conversations[index].turns = turns
        }
    }

    var current: Conversation? {
        conversations.first { $0.id == currentID }
    }

    /// The turn the closed notch previews: the latest one of the current conversation.
    var latestTurn: AgentTurn? { current?.turns.last }

    var isRunning: Bool { latestTurn?.phase.isActive ?? false }

    var canSend: Bool {
        agent != nil && !isRunning && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Whether the closed notch should widen to show what the agent is doing.
    var showsPreview: Bool { (previewTurn?.phase.isActive ?? false) || hasUnseenReply }

    /// The turn the closed notch shows: one waiting for approval in any conversation first, then
    /// the current conversation's if it's working, then any other conversation that is.
    var previewTurn: AgentTurn? {
        if let request = runtime.approvals.pending.first, let id = UUID(uuidString: request.sessionKey),
           let turn = conversations.first(where: { $0.id == id })?.turns.last {
            return turn
        }
        if let turn = latestTurn, turn.phase.isActive { return turn }
        if let running = conversations.first(where: { runtime.isRunning($0.id) }), let turn = running.turns.last {
            return turn
        }
        return latestTurn
    }

    /// How many conversations have a turn running.
    var runningCount: Int { runtime.running.count }

    // MARK: - Model

    /// Models on offer for `agent`. Codex's list is read from its own files, so it is reloaded
    /// each time the notch opens in case the account's models changed.
    func modelMenu(for agent: DetectedAgent) -> AgentModelMenu {
        if let menu = modelMenus[agent.id] { return menu }
        guard let backend = AgentChatBackend(agentID: agent.id) else { return .empty }
        let folder = agent.dataDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) }
        let cache = folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent("models_cache.json")) }
        let config = folder.flatMap { try? String(contentsOf: $0.appendingPathComponent("config.toml"), encoding: .utf8) }
        let menu = backend.modelMenu(codexModelsCache: cache, codexConfig: config)
        modelMenus[agent.id] = menu
        return menu
    }

    func model(for agent: DetectedAgent) -> String? { modelChoice[agent.id] }
    func effort(for agent: DetectedAgent) -> String? { effortChoice[agent.id] }

    func setModel(_ model: String?, for agent: DetectedAgent) {
        modelChoice[agent.id] = model
        // Keep the effort only if the new model supports it.
        if let effort = effortChoice[agent.id], !modelMenu(for: agent).efforts(for: model).contains(effort) {
            effortChoice[agent.id] = nil
        }
        defaults.set(modelChoice, forKey: Self.modelKey)
        defaults.set(effortChoice, forKey: Self.effortKey)
    }

    func setEffort(_ effort: String?, for agent: DetectedAgent) {
        effortChoice[agent.id] = effort
        defaults.set(effortChoice, forKey: Self.effortKey)
    }

    /// What the header shows: the model in use, as precisely as NOTCHY knows it.
    func modelLabel(for agent: DetectedAgent) -> String {
        let menu = modelMenu(for: agent)
        let reported = current?.agentID == agent.id ? current?.turns.last(where: { $0.model != nil })?.model : nil
        let reportedName = modelName(reported)
        if let choice = modelChoice[agent.id] {
            let chosen = menu.name(of: choice) ?? choice
            // "Opus" until a reply says which Opus, then "Opus 5.5".
            if let reportedName, reportedName.localizedCaseInsensitiveContains(chosen) { return reportedName }
            return chosen
        }
        return reportedName ?? menu.name(of: menu.defaultModelID) ?? "Default"
    }

    // MARK: - Actions

    func send() {
        guard canSend, let agent, let command = agent.commandLine,
              let backend = AgentChatBackend(agentID: agent.id) else { return }
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let files = attachments.map(\.path)
        // Sent: the draft it came from is done with.
        drafts.save(Draft(text: "", attachments: []), for: draftKey(currentID))
        persistDrafts()

        // A conversation belongs to one agent; switching the default starts a new one.
        if current == nil || current?.agentID != agent.id {
            let conversation = Conversation(agentID: agent.id, agentName: agent.definition.name,
                                            workingDirectory: projectFolder)
            conversations.insert(conversation, at: 0)
            currentID = conversation.id
        }
        guard let conversationID = currentID else { return }

        draft = ""
        attachments = []
        run(AgentTurn(id: UUID().uuidString, prompt: prompt, attachments: files),
            in: conversationID, agent: agent, command: command, backend: backend)
    }

    /// Runs the last prompt again, replacing its answer.
    func regenerate() {
        guard !isRunning, let agent, let command = agent.commandLine,
              let backend = AgentChatBackend(agentID: agent.id),
              let id = currentID, let index = index(of: id),
              conversations[index].agentID == agent.id,
              let last = conversations[index].turns.popLast()
        else { return }
        run(AgentTurn(id: UUID().uuidString, prompt: last.prompt, attachments: last.attachments),
            in: id, agent: agent, command: command, backend: backend)
    }

    func stop() {
        guard let id = currentID, let index = index(of: id) else { return }
        runtime.cancel(id)
        // Show it stopped at once; the session's own `.cancelled` then finds the turn already ended.
        if let turnIndex = conversations[index].turns.indices.last, conversations[index].turns[turnIndex].phase.isActive {
            conversations[index].turns[turnIndex].stop()
            replyEnded()
        }
    }

    func stopAll() {
        runtime.closeAll()
    }

    // MARK: - Approvals

    /// Approvals waiting across every conversation.
    var pendingApprovals: [ApprovalRequest] { runtime.approvals.pending }

    /// The current conversation's approvals, oldest first.
    var currentApprovals: [ApprovalRequest] {
        guard let id = currentID else { return [] }
        return runtime.approvals.pending(for: id.uuidString)
    }

    func decide(_ request: ApprovalRequest, _ decision: ApprovalDecision) {
        runtime.approvals.decide(request, decision)
    }

    /// Shows the conversation an approval belongs to.
    func showConversation(for request: ApprovalRequest) {
        guard let id = UUID(uuidString: request.sessionKey), index(of: id) != nil, id != currentID else { return }
        stashDraft()
        currentID = id
        restoreDraft()
    }

    /// Conversations with a turn running right now, newest first.
    var runningConversations: [Conversation] {
        conversations.filter { runtime.isRunning($0.id) }
    }

    /// Starts a new chat. Whatever was typed in the conversation being left stays with it.
    func newConversation() {
        guard currentID != nil else { return }
        stashDraft()
        currentID = nil
        restoreDraft()
    }

    func open(_ conversation: Conversation) {
        guard conversation.id != currentID else { return }
        stashDraft()
        currentID = conversation.id
        restoreDraft()
    }

    // MARK: - Drafts

    /// Whether a saved session has an unsent draft waiting (for the History page).
    func hasDraft(sessionID: String) -> Bool { drafts.hasDraft(for: sessionID) }

    /// Saves what's in the input for the conversation on screen. Also called as the notch closes
    /// and as NOTCHY quits, so nothing typed is lost.
    func stashDraft() {
        drafts.save(Draft(text: draft, attachments: attachments.map(\.path)), for: draftKey(currentID))
        persistDrafts()
    }

    private func restoreDraft() {
        let saved = drafts.draft(for: draftKey(currentID))
        draft = saved?.text ?? ""
        attachments = (saved?.attachments ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The agent's session id once known (stable across launches), else NOTCHY's own id.
    private func draftKey(_ id: UUID?) -> String {
        guard let id else { return DraftStore.newChatKey }
        return conversations.first { $0.id == id }?.agentSessionID ?? id.uuidString
    }

    private func persistDrafts() {
        if let data = try? JSONEncoder().encode(drafts) { defaults.set(data, forKey: Self.draftsKey) }
    }

    func notchDidOpen() {
        changingPreview { hasUnseenReply = false }
        modelMenus = [:]
        store.refreshForNotch()
    }

    /// Attaches files and says so: "2 files attached", or why something wasn't.
    func attach(_ urls: [URL]) {
        var added: [URL] = [], duplicates = 0, missing = 0
        for url in urls {
            guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { missing += 1; continue }
            if attachments.contains(url) || added.contains(url) { duplicates += 1; continue }
            added.append(url)
        }
        let notice: Notice?
        if !added.isEmpty {
            let names = added.count == 1 ? "“\(added[0].lastPathComponent)”" : "\(added.count) files"
            notice = Notice(kind: .success, text: "\(names) attached")
        } else if duplicates > 0 {
            notice = Notice(kind: .warning, text: duplicates == 1 ? "Already attached" : "Those files are already attached")
        } else if missing > 0 {
            notice = Notice(kind: .warning, text: "Couldn't attach that: it isn't a file on this Mac")
        } else {
            notice = nil
        }
        // One animated change for the chips and the confirmation: separate back-to-back animated
        // changes make SwiftUI redraw in between and drop the second one.
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
            attachments += added
            if let notice { self.notice = notice }
        }
        if let notice { scheduleNoticeExpiry(notice) }
        if !added.isEmpty { onAttached?() }
    }

    /// Set by the window controller: a tap on the trackpad when files are attached.
    var onAttached: (() -> Void)?

    private func scheduleNoticeExpiry(_ notice: Notice) {
        let id = notice.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard self?.notice?.id == id else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.notice = nil }
        }
    }

    func removeAttachment(_ url: URL) {
        attachments.removeAll { $0 == url }
    }

    func chooseAttachments() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Attach files for \(agent?.definition.name ?? "the agent") to look at"
        panel.prompt = "Attach"
        panel.directoryURL = projectFolder
        isShowingPicker = true
        defer { isShowingPicker = false }
        NSApp.activate()
        if panel.runModal() == .OK { attach(panel.urls) }
    }

    func chooseProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        panel.message = "Choose the project \(agent?.definition.name ?? "the agent") should work in"
        panel.directoryURL = projectFolder
        isShowingPicker = true
        defer { isShowingPicker = false }
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { setProjectFolder(url) }
    }

    func setProjectFolder(_ url: URL) {
        projectFolder = url
        recentFolders.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        recentFolders.insert(url, at: 0)
        recentFolders = Array(recentFolders.prefix(6))
        defaults.set(url.path, forKey: Self.folderKey)
        defaults.set(recentFolders.map(\.path), forKey: Self.recentFoldersKey)
        // The agent's working folder is part of a conversation; a new folder means a new one.
        if current != nil, !isRunning { newConversation() }
    }

    // MARK: - Running

    private func run(_ turn: AgentTurn, in conversationID: UUID, agent: DetectedAgent,
                     command: CommandInstall, backend: AgentChatBackend) {
        guard let index = index(of: conversationID) else { return }
        changingPreview { conversations[index].turns.append(turn) }
        conversations[index].updated = .now
        let conversation = conversations[index]
        Task {
            let capabilities = await store.resolvedCapabilities(of: agent) ?? .baseline(for: backend)
            // The user may have stopped the turn while capabilities were being read.
            guard let index = self.index(of: conversationID),
                  conversations[index].turns.last?.id == turn.id,
                  conversations[index].turns.last?.phase.isActive == true else { return }
            start(turn, in: conversationID, conversation: conversation, agent: agent, command: command,
                  capabilities: capabilities)
        }
    }

    private func start(_ turn: AgentTurn, in conversationID: UUID, conversation: Conversation, agent: DetectedAgent,
                       command: CommandInstall, capabilities: ProviderCapabilities) {
        do {
            try runtime.send(
                Self.compose(turn.prompt, attachments: turn.attachments),
                conversation: conversationID, agent: agent, capabilities: capabilities, command: command,
                workingDirectory: conversation.workingDirectory.path, resumeID: conversation.agentSessionID,
                searchPath: store.searchPath,
                options: TurnOptions(model: modelChoice[agent.id], effort: effortChoice[agent.id]),
                onEvent: { [weak self] event in self?.apply(event, to: conversationID, turnID: turn.id) })
        } catch {
            apply(.failed(message: "Couldn't start \(conversation.agentName): \(error.localizedDescription)"),
                  to: conversationID, turnID: turn.id)
        }
    }

    private func apply(_ event: AgentChatEvent, to conversationID: UUID, turnID: String) {
        guard let index = index(of: conversationID),
              let turnIndex = conversations[index].turns.lastIndex(where: { $0.id == turnID })
                ?? conversations[index].turns.indices.last
        else { return }
        if case let .sessionStarted(id, _) = event {
            if conversations[index].agentSessionID == nil {
                // Any draft saved under NOTCHY's id moves to the agent's, which is stable.
                drafts.rename(conversationID.uuidString, to: id)
                persistDrafts()
            }
            conversations[index].agentSessionID = id
        }
        let wasActive = conversations[index].turns[turnIndex].phase.isActive
        conversations[index].turns[turnIndex].apply(event)
        if wasActive, !conversations[index].turns[turnIndex].phase.isActive {
            replyEnded()
        }
    }

    /// Tells the closed notch there's something to see.
    private func replyEnded() {
        changingPreview { hasUnseenReply = true }
        onReplyEnded?()
    }

    /// Set by the window controller, which knows whether the notch is open (and so whether the
    /// reply has been seen as it arrived).
    var onReplyEnded: (() -> Void)?
    /// Set by the window controller to animate changes that resize the closed notch.
    var onPreviewChange: ((() -> Void) -> Void)?

    private func changingPreview(_ change: () -> Void) {
        if let onPreviewChange { onPreviewChange(change) } else { change() }
    }

    private func index(of id: UUID) -> Int? {
        conversations.firstIndex { $0.id == id }
    }

    /// The prompt as the agent receives it: the user's words, then any attached paths.
    static func compose(_ prompt: String, attachments: [String]) -> String {
        guard !attachments.isEmpty else { return prompt }
        return prompt + "\n\nAttached files:\n" + attachments.map { "- \($0)" }.joined(separator: "\n")
    }
}
