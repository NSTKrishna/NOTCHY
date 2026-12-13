import AppKit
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
    private(set) var projectFolder: URL
    private(set) var recentFolders: [URL]
    /// A reply finished (or failed) while the notch was closed and hasn't been seen yet.
    private(set) var hasUnseenReply = false

    private let store: AgentStore
    let library = SessionLibrary()
    /// The agent the user switched to; `nil` follows whichever agent is most active.
    private(set) var pickedAgentID: String?
    private var running: [UUID: AgentProcess] = [:]
    private let defaults: UserDefaults
    private static let folderKey = "projectFolder"
    private static let recentFoldersKey = "recentProjectFolders"
    private static let modelKey = "modelChoice"
    private static let effortKey = "effortChoice"

    /// The user's model and effort per agent. Absent means "the agent's own default".
    private(set) var modelChoice: [String: String]
    private(set) var effortChoice: [String: String]
    private var modelMenus: [String: AgentModelMenu] = [:]

    init(store: AgentStore, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        let saved = defaults.string(forKey: Self.folderKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
        projectFolder = saved.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? home
        modelChoice = defaults.dictionary(forKey: Self.modelKey) as? [String: String] ?? [:]
        effortChoice = defaults.dictionary(forKey: Self.effortKey) as? [String: String] ?? [:]
        recentFolders = (defaults.stringArray(forKey: Self.recentFoldersKey) ?? [])
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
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
    var showsPreview: Bool { isRunning || hasUnseenReply }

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
        running[id]?.terminate()
        if var turn = conversations[index].turns.popLast() {
            turn.stop()
            conversations[index].turns.append(turn)
        }
    }

    func stopAll() {
        running.values.forEach { $0.terminate() }
    }

    func newConversation() {
        currentID = nil
        draft = ""
        attachments = []
    }

    func open(_ conversation: Conversation) {
        currentID = conversation.id
    }

    func notchDidOpen() {
        changingPreview { hasUnseenReply = false }
        modelMenus = [:]
        store.refreshForNotch()
    }

    func attach(_ urls: [URL]) {
        for url in urls where url.isFileURL && !attachments.contains(url) {
            attachments.append(url)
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
        panel.directoryURL = projectFolder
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

        let process = AgentProcess(
            executable: command.path,
            arguments: backend.arguments(sessionID: conversation.agentSessionID,
                                         workingDirectory: conversation.workingDirectory.path,
                                         model: modelChoice[agent.id],
                                         effort: effortChoice[agent.id]),
            workingDirectory: conversation.workingDirectory.path,
            searchPath: store.searchPath,
            backend: backend
        )
        running[conversationID] = process
        do {
            try process.start(
                prompt: Self.compose(turn.prompt, attachments: turn.attachments),
                onEvent: { [weak self] event in self?.apply(event, to: conversationID, turnID: turn.id) },
                onExit: { [weak self] status, errors in
                    self?.processExited(conversationID: conversationID, turnID: turn.id, status: status, errors: errors)
                }
            )
        } catch {
            running[conversationID] = nil
            apply(.failed(message: "Couldn't start \(conversation.agentName): \(error.localizedDescription)"),
                  to: conversationID, turnID: turn.id)
        }
    }

    private func apply(_ event: AgentChatEvent, to conversationID: UUID, turnID: String) {
        guard let index = index(of: conversationID),
              let turnIndex = conversations[index].turns.lastIndex(where: { $0.id == turnID })
        else { return }
        if case let .sessionStarted(id, _) = event {
            conversations[index].agentSessionID = id
        }
        let wasActive = conversations[index].turns[turnIndex].phase.isActive
        conversations[index].turns[turnIndex].apply(event)
        if wasActive, !conversations[index].turns[turnIndex].phase.isActive {
            replyEnded()
        }
    }

    private func processExited(conversationID: UUID, turnID: String, status: Int32, errors: String) {
        running[conversationID] = nil
        guard let index = index(of: conversationID),
              let turn = conversations[index].turns.last(where: { $0.id == turnID }),
              turn.phase.isActive
        else { return }
        // The agent exited without saying how the turn ended.
        let detail = errors.split(whereSeparator: \.isNewline).last.map(String.init)?
            .trimmingCharacters(in: .whitespaces)
        apply(status == 0
                ? .finished(result: nil)
                : .failed(message: detail.flatMap { $0.isEmpty ? nil : $0 } ?? "\(conversations[index].agentName) exited with status \(status)."),
              to: conversationID, turnID: turnID)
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
