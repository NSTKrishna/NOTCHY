import AppKit
import AVFoundation
import SwiftUI
import Observation
import UniformTypeIdentifiers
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
        /// The title a reopened session is listed under. Its transcript may load later, or start
        /// partway through a long session.
        var savedTitle: String?

        var title: String { savedTitle ?? turns.first?.prompt ?? "New conversation" }
    }

    private(set) var conversations: [Conversation] = []
    private(set) var currentID: UUID? {
        didSet {
            guard currentID != oldValue else { return }
            noteCurrentIdentity()
            rememberCurrentSession()
        }
    }
    /// The agent and session of the conversation on screen. Kept on their own because views that only
    /// need these would otherwise be redrawn by every word streamed into `conversations`.
    private(set) var currentAgentID: String?
    private(set) var currentSessionID: String?
    /// The agents' own sessions behind the conversations working here.
    private(set) var workingSessionIDs: Set<String> = []

    private func noteCurrentIdentity() {
        let current = current
        if currentAgentID != current?.agentID { currentAgentID = current?.agentID }
        if currentSessionID != current?.agentSessionID { currentSessionID = current?.agentSessionID }
        let working = Set(conversations.filter { $0.turns.last?.phase.isActive == true }.compactMap(\.agentSessionID))
        if workingSessionIDs != working { workingSessionIDs = working }
    }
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
    /// The conversation whose reply finished (or failed) while the notch was closed and hasn't been
    /// seen yet. Not always the one on screen: several can run side by side.
    private(set) var unseenReplyID: UUID?

    /// How long "Done" stays in the closed notch after a reply finishes.
    static let doneShowsFor: Double = 5

    /// Claude Code and Codex sessions started anywhere on this Mac, followed live.
    let live = LiveSessionMonitor()
    /// A session started outside NOTCHY finished while the notch was closed: the closed notch
    /// shows it until the notch is opened (or a couple of minutes pass).
    private(set) var unseenOutsideSessionID: String?
    /// Sessions NOTCHY itself has run, which already show as its own conversations.
    @ObservationIgnored private var startedHere: Set<String> = []
    /// Sessions elsewhere the user turned down, by choosing a new chat, an agent or a folder while
    /// they were around: the notch doesn't switch to them by itself. Ones that start later still join.
    @ObservationIgnored private var declinedTargets: Set<String> = []

    /// Voice input, Perch's own (not the system's dictation).
    let voice = VoiceInput()
    /// ⌃⌥V couldn't be registered (another app owns it).
    var voiceShortcutTaken = false
    /// Reads the agent's questions and replies aloud during a call.
    let speech = SpeechOutput()
    /// The call under way with the conversation on screen, if there is one.
    private(set) var call: CallFlow?
    /// The reply of the turn under way, said sentence by sentence as it arrives.
    @ObservationIgnored private var spoken = SpokenStream()
    @ObservationIgnored private var spokenTurnID: String?
    /// What Perch says for itself in a call: that it heard, what the agent is doing, that it is still at it.
    @ObservationIgnored private var narration = CallNarration()
    /// A small model that puts things into words, for a call with Claude Code. See `startNarrator()`.
    @ObservationIgnored private var narrator: ClaudeNarrator?
    @ObservationIgnored private var narrationClock: Task<Void, Never>?
    /// On unless turned off: `defaults write dev.notchy.Notchy callNarrator -bool false`.
    private static var narratorOn: Bool { UserDefaults.standard.object(forKey: "callNarrator") as? Bool ?? true }
    /// What is being said right now, to tell the user's voice from Perch's own coming back.
    @ObservationIgnored private var beingSaid = ""
    /// Talking over Perch's voice interrupts it. On unless turned off:
    /// `defaults write dev.notchy.Notchy callBargeIn -bool false`.
    private static var bargeIn: Bool { UserDefaults.standard.object(forKey: "callBargeIn") as? Bool ?? true }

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
    private static let lastSessionKey = "lastSession"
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

        // Left out of the outside list: sessions Perch started, and any it's running a turn in now.
        live.ownSessionIDs = { [weak self] in
            guard let self else { return [] }
            let running = self.conversations.filter { self.runtime.isRunning($0.id) }.compactMap(\.agentSessionID)
            return self.startedHere.union(running)
        }
        live.applyChange = { [weak self] change in self?.changingPreview(change) ?? change() }
        live.onSessionChange = { [weak self] session, started in self?.outsideSessionChanged(session, started: started) }
    }

    // MARK: - The session on screen, across launches

    /// Notes which session is on screen, so NOTCHY reopens it after a restart instead of a blank
    /// chat. A new chat is remembered as such: after a restart it's still a new chat.
    private func rememberCurrentSession() {
        guard let current, let id = current.agentSessionID else {
            // A new chat, or a conversation the agent hasn't named yet (it is once the reply starts).
            if currentID == nil { defaults.removeObject(forKey: Self.lastSessionKey) }
            return
        }
        // Until its transcript has loaded, a reopened session keeps the title it was saved with.
        let saved = defaults.dictionary(forKey: Self.lastSessionKey) as? [String: String]
        let title = current.savedTitle ?? current.turns.first?.prompt ?? (saved?["id"] == id ? saved?["title"] : nil) ?? current.title
        defaults.set(["id": id, "agentID": current.agentID, "title": title,
                      "folder": current.workingDirectory.path], forKey: Self.lastSessionKey)
    }

    /// At launch: reopens the session that was on screen when NOTCHY last quit, transcript and
    /// unsent draft included. Does nothing if the user has already moved on.
    func restoreLastSession() async {
        guard currentID == nil,
              let saved = defaults.dictionary(forKey: Self.lastSessionKey) as? [String: String],
              let id = saved["id"], let agentID = saved["agentID"],
              let agent = store.chatCapable.first(where: { $0.id == agentID }),
              let dataDirectory = agent.dataDirectory else { return }
        // Find the session's log: Claude Code names it after the session, Codex ends its name with it.
        let file = await Task.detached(priority: .userInitiated) {
            AgentSessionLog.sessionFiles(agentID: agentID, dataDirectory: dataDirectory).first { file in
                ((file.path as NSString).lastPathComponent as NSString).deletingPathExtension.hasSuffix(id)
            }
        }.value
        guard let file, currentID == nil, draft.isEmpty else { return }
        openSession(AgentSessionSummary(id: id, agentID: agentID, title: saved["title"] ?? "",
                                        workingDirectory: saved["folder"], updated: file.modified, path: file.path),
                    pickingAgent: false)
    }

    // MARK: - Sessions outside NOTCHY

    /// A session working elsewhere (VS Code, a terminal) becomes the notch's conversation when the
    /// notch has nothing of its own on screen (an empty new chat): what you type joins that session
    /// instead of starting another.
    private func targetIfIdle(_ session: LiveSession) {
        guard current == nil, !isRunning, attachments.isEmpty,
              draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !declinedTargets.contains(session.id), !startedHere.contains(session.id),
              pickedAgentID == nil || pickedAgentID == session.agentID,
              store.chatCapable.contains(where: { $0.id == session.agentID }) else { return }
        openSession(summary(of: session), pickingAgent: false)
    }

    private func declineSessionsElsewhere() {
        declinedTargets.formUnion(live.sessions.map(\.id))
    }

    /// A live session as History knows sessions, to open it in the notch.
    func summary(of session: LiveSession) -> AgentSessionSummary {
        AgentSessionSummary(id: session.id, agentID: session.agentID, title: session.title ?? session.turn.prompt,
                            workingDirectory: session.workingDirectory, updated: session.lastEvent, path: session.path)
    }

    /// The live session elsewhere that the conversation on screen continues, if it's still working there.
    var currentOutsideSession: LiveSession? {
        guard let id = current?.agentSessionID else { return nil }
        return live.working.first { $0.id == id }
    }

    // MARK: - Voice

    /// The mic: starts listening (what's said joins whatever is typed already) or stops. Stopping a
    /// voice command from the mic keeps the words without sending them.
    func toggleVoice() {
        if call != nil { return callTalk() }
        if voice.isListening {
            voice.cancel()
            return
        }
        listen(sendWhenDone: false)
    }

    /// ⌃⌥V from anywhere: listen, then send what was said as soon as you stop talking. Pressing it
    /// again while listening sends straight away.
    func voiceCommand() {
        if call != nil { return callTalk() }
        if voice.isListening {
            voice.stop()
            return
        }
        listen(sendWhenDone: true)
    }

    private func listen(sendWhenDone: Bool) {
        let base = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        voice.onTranscript = { [weak self] text in
            self?.draft = base.isEmpty ? text : base + " " + text
        }
        voice.onFinish = sendWhenDone ? { [weak self] transcript, cancelled in
            guard let self, !cancelled, !transcript.isEmpty else { return }
            self.voice.onTranscript = nil
            self.send()
        } : nil
        voice.start()
    }

    // MARK: - Call

    /// A call with the agent in the conversation on screen: say what you want, it works, it reads
    /// out its questions and the gist of its replies, and listens again. Typing and the buttons
    /// work as ever while it's on.
    func toggleCall() {
        call == nil ? startCall() : endCall()
    }

    func startCall() {
        guard call == nil, agent != nil else { return }
        voice.cancel()
        let hears = Self.bargeIn && !Self.dryCall
        var flow = CallFlow(hearsInterruptions: hears)
        voice.wantsEchoCancelling = hears
        // Before anything is said, if the microphone is already allowed; else when it first listens.
        if hears, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized { CallAudio.shared.setEchoCancelling(true) }
        speech.warmUp()
        narration = CallNarration()
        if isRunning { narration.turnBegan(at: .now) }
        startNarrator()
        narrationClock = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.narrationTick()
            }
        }
        // A reply already under way is picked up at its next block of text, not mid-sentence.
        spokenTurnID = isRunning ? currentID.flatMap(index(of:)).flatMap { conversations[$0].turns.last?.id } : nil
        spoken = SpokenStream(joiningMidTurn: true)
        let effects = flow.start(question: currentQuestion.map(SpokenText.question), working: isRunning)
        call = flow
        perform(effects)
    }

    func endCall() {
        guard call != nil else { return }
        call = nil
        speech.stop()
        stopListeningQuietly()
        voice.wantsEchoCancelling = false
        CallAudio.shared.setEchoCancelling(false)
        narrationClock?.cancel()
        narrationClock = nil
        narrator?.close()
        narrator = nil
    }

    /// The user wants the floor: stops the speech and listens, or sends what was said so far.
    func callTalk() {
        drive(.talk)
    }

    /// Says a part of the reply while the agent goes on working.
    private func sayMeanwhile(_ text: String?) {
        if let text { drive(.saying(text)) }
    }

    /// The stream for the turn that is speaking: a new turn starts a new one.
    private func followSpoken(_ turnID: String) {
        guard spokenTurnID != turnID else { return }
        spokenTurnID = turnID
        spoken = SpokenStream()
        narration.turnBegan(at: .now)
    }

    // MARK: - Narrator

    /// The narrator's model runs through the same CLI as the conversation's agent, so what it is
    /// shown goes nowhere the conversation doesn't already go. Only Claude Code has a small model
    /// that starts fast enough; with another agent Perch still says what needs no model.
    private func startNarrator() {
        guard Self.narratorOn, narrator == nil, let agent, AgentChatBackend(agentID: agent.id) == .claudeCode,
              let command = agent.commandLine else { return }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = store.searchPath.joined(separator: ":")
        environment["NO_COLOR"] = "1"
        let narrator = ClaudeNarrator(executable: command.path, environment: environment)
        narrator.warmUp()
        self.narrator = narrator
    }

    /// While the agent works and nothing is said for a while, says that it is still working.
    private func narrationTick() {
        guard Self.narratorOn, call?.stage == .working, isRunning, latestTurn?.phase != .waitingForApproval,
              let line = narration.tick(at: .now) else { return }
        drive(.saying(line))
    }

    /// What was said to Perch isn't for the agent: it leaves the message, unless more was typed since.
    private func forget(_ heard: String) {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == heard { draft = "" }
    }

    /// The user talked over the agent at work, and what they said can't be sent while it runs.
    /// Finds out what they want: to know how it is going, to stop it, or to add something for later.
    private func interject() {
        let heard = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !heard.isEmpty, let turn = latestTurn else { return }
        let work = turn.steps.suffix(8).map { $0.state == .running ? $0.title : $0.pastTitle } + [String(turn.text.suffix(300))]
        Task { @MainActor [weak self] in
            var action = Interjection.guess(heard)
            if let narrator = self?.narrator,
               let reply = await narrator.ask(NarratorPrompts.interjection(heard: heard, task: turn.prompt, work: work), timeout: .seconds(4)) {
                action = NarratorPrompts.interjection(from: reply)
            }
            // Only if it is still that turn, still running.
            guard let self, self.call != nil, self.isRunning, let now = self.latestTurn, now.id == turn.id else { return }
            switch action {
            case let .status(text):
                self.forget(heard)
                self.drive(.saying(text ?? CallNarration.status(of: now)))
            case .stop:
                self.forget(heard)
                self.stop()
            case .hold:
                self.drive(.saying(Interjection.heldLine))
            }
        }
    }

    private func drive(_ event: CallFlow.Event) {
        guard var flow = call else { return }
        let effects = flow.handle(event)
        call = flow
        perform(effects)
    }

    /// Development aid: `NOTCHY_CALL=dry` starts a call with the prompt from `NOTCHY_SEND` that
    /// never opens the microphone and writes what it does to standard error.
    private static let dryCall = ProcessInfo.processInfo.environment["NOTCHY_CALL"] == "dry"

    private func perform(_ effects: [CallFlow.Effect]) {
        if Self.dryCall {
            FileHandle.standardError.write(Data("call: \(effects) → \(call.map { "\($0.stage)" } ?? "ended")\n".utf8))
        }
        for effect in effects {
            switch effect {
            case .listen:
                listenInCall()
            case .watch:
                watchInCall()
            case .finishListening:
                voice.stop()
            case .cancelListening:
                stopListeningQuietly()
            case let .speak(text):
                beingSaid = speech.isSpeaking ? beingSaid + " " + text : text
                narration.said(at: .now)
                speech.speak(text) { [weak self] in
                    self?.narration.said(at: .now)
                    self?.drive(.spoke)
                }
            case .stopSpeaking:
                speech.stop()
            case .submit:
                // Said over the agent at work: it can't be sent now.
                if isRunning, currentQuestion == nil {
                    interject()
                    continue
                }
                send()
                // Nothing went out (no agent, say): say so, so the call doesn't wait for a reply that isn't coming.
                if !isRunning {
                    drive(.turnEnded("That couldn't be sent."))
                } else if Self.narratorOn {
                    drive(.saying(narration.acknowledgement())) // Heard: the agent may take a while to say anything.
                }
            }
        }
    }

    private func listenInCall() {
        guard !Self.dryCall else { return }
        let base = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        voice.onTranscript = { [weak self] text in
            self?.draft = base.isEmpty ? text : base + " " + text
        }
        voice.onFinish = { [weak self] transcript, cancelled in
            guard let self else { return }
            self.voice.onTranscript = nil
            if cancelled {
                self.drive(.stoppedListening)
            } else {
                self.drive(transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .heardNothing : .heard)
            }
        }
        // No microphone or no permission: a call can't go on. Why is shown above the input.
        voice.onProblem = { [weak self] in self?.endCall() }
        // After an interruption the microphone is already on, with the words that did it.
        if voice.watching { voice.takeFloor() } else { voice.start() }
    }

    /// Opens the microphone while Perch speaks, to notice the user talking over it. Only where
    /// Perch's own voice is taken out of what the microphone hears; otherwise it would hear itself.
    private func watchInCall() {
        guard !Self.dryCall, speech.playsThroughEngine, CallAudio.shared.cancelsEcho, !voice.isHearing else { return }
        voice.onTranscript = { [weak self] heard in
            guard let self, self.voice.watching, !SpokenText.isEcho(heard, of: self.beingSaid) else { return }
            self.drive(.interrupted)
        }
        voice.onFinish = nil
        voice.onProblem = nil
        voice.start(watching: true)
    }

    /// Ends listening without anything acting on what was heard.
    private func stopListeningQuietly() {
        voice.onTranscript = nil
        voice.onFinish = nil
        voice.onProblem = nil
        voice.cancel()
    }

    /// Starts or stops following sessions started outside NOTCHY, for the agents found.
    func followOutsideSessions(_ enabled: Bool) {
        guard enabled else { live.stop(); return }
        var folders: [String: String] = [:]
        for agent in store.agents where !store.hiddenIDs.contains(agent.id) {
            if let data = agent.dataDirectory { folders[agent.id] = data }
        }
        live.watch(folders)
    }

    func detectedAgent(id: String) -> DetectedAgent? { store.agents.first { $0.id == id } }

    private func outsideSessionChanged(_ session: LiveSession, started: Bool) {
        if started {
            if unseenOutsideSessionID == session.id { changingPreview { unseenOutsideSessionID = nil } }
            targetIfIdle(session)
            store.refreshForNotch() // Which agent is in use may have changed: the side dock's logo follows it.
            return
        }
        // The session on screen went on elsewhere: show what it did there.
        if let current, current.agentSessionID == session.id { reloadTranscript(of: current.id, from: summary(of: session)) }
        changingPreview { unseenOutsideSessionID = session.id }
        onReplyEnded?() // A tap on the trackpad; cleared at once if the notch is open.
        let id = session.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.doneShowsFor))
            guard let self, self.unseenOutsideSessionID == id else { return }
            self.changingPreview { self.unseenOutsideSessionID = nil }
        }
    }

    /// What the closed notch shows: a turn with the agent it belongs to.
    struct ClosedPreview {
        let turn: AgentTurn
        let agent: DetectedAgent?
        /// When the current step began, if known from the agent's log; otherwise the view times it.
        let stepStarted: Date?
        /// From a session started outside NOTCHY.
        let isOutside: Bool
        /// The project it works in, shown beside the logo for sessions elsewhere.
        var project: String?
    }

    /// NOTCHY's own work first, then sessions running elsewhere, then replies not yet seen.
    var closedPreview: ClosedPreview? {
        if let conversation = busyConversation, let turn = conversation.turns.last, turn.phase.isActive {
            return ClosedPreview(turn: turn, agent: detectedAgent(id: conversation.agentID), stepStarted: nil, isOutside: false)
        }
        if let session = live.working.first {
            return outsidePreview(session)
        }
        if let id = unseenReplyID, let conversation = conversations.first(where: { $0.id == id }),
           let turn = conversation.turns.last {
            return ClosedPreview(turn: turn, agent: detectedAgent(id: conversation.agentID), stepStarted: nil, isOutside: false)
        }
        if let id = unseenOutsideSessionID, let session = live.session(id: id) {
            return outsidePreview(session)
        }
        return nil
    }

    private func outsidePreview(_ session: LiveSession) -> ClosedPreview {
        ClosedPreview(turn: session.turn, agent: detectedAgent(id: session.agentID),
                      stepStarted: session.stepStarted, isOutside: true, project: session.projectName)
    }

    /// Everything working right now: NOTCHY's conversations and sessions elsewhere.
    var workingCount: Int { runtime.running.count + live.working.count }

    /// What an agent's pet is up to: working anywhere on this Mac, or waiting for an answer here.
    func petMood(for agentID: String) -> PetMood {
        let isCurrent = agent?.id == agentID
        if isCurrent, !pendingApprovals.isEmpty || !pendingQuestions.isEmpty { return .waiting }
        if live.working.contains(where: { $0.agentID == agentID }) || (isCurrent && !runtime.running.isEmpty) { return .working }
        return .idle
    }

    /// The agent whose pet the side tab shows: the one in use, unless only another is working.
    var petAgent: DetectedAgent? {
        guard let agent, petMood(for: agent.id) == .idle, let busy = live.working.first else { return agent }
        return detectedAgent(id: busy.agentID) ?? agent
    }

    // MARK: - State for the views

    /// The agent the notch talks to: the open conversation's, else the one the user switched to,
    /// else the most active (running now, or used most recently).
    var agent: DetectedAgent? {
        let available = store.chatCapable
        if let id = currentAgentID, let agent = available.first(where: { $0.id == id }) { return agent }
        if let picked = pickedAgentID, let agent = available.first(where: { $0.id == picked }) { return agent }
        return store.mostActiveAgent
    }

    /// Whether the Mac has been searched for agents yet: until then, none found means nothing.
    var hasLookedForAgents: Bool { store.hasScanned }

    /// Agents the switcher offers, most active first.
    var availableAgents: [DetectedAgent] { store.chatCapable }

    func isRunning(_ agent: DetectedAgent) -> Bool { store.isRunning(agent) }

    /// What the agent is doing on this Mac, for the switcher: "2 sessions in Terminal", "Not running".
    func activityLine(for agent: DetectedAgent) -> String {
        let activity = store.activity(of: agent)
        return [activitySummary(activity), sessionHosts(activity)].compactMap { $0 }.joined(separator: " ")
    }

    /// Switches the notch to `agent` (or back to following activity when `nil`).
    func switchAgent(to agent: DetectedAgent?) {
        pickedAgentID = agent?.id
        declineSessionsElsewhere()
        // One that's working keeps going on its own; it stays listed under "Running now".
        if let current, current.agentID != (agent ?? store.mostActiveAgent)?.id {
            newConversation()
        }
    }

    /// Opens a saved session in the notch, ready to continue. Chosen by the user, it also makes
    /// that agent the one the notch talks to; restored at launch, Automatic stays as it was.
    func openSession(_ session: AgentSessionSummary, pickingAgent: Bool = true) {
        guard let agent = store.chatCapable.first(where: { $0.id == session.agentID }) else { return }
        if pickingAgent { pickedAgentID = agent.id }
        declinedTargets.remove(session.id)
        leaveConversation()
        defer { restoreDraft() }
        if let existing = conversations.first(where: { $0.agentSessionID == session.id }) {
            currentID = existing.id
            // It may have gone on elsewhere since it was opened here.
            if session.updated > existing.updated.addingTimeInterval(5) { reloadTranscript(of: existing.id, from: session) }
            return
        }
        let folder = session.workingDirectory.map { URL(fileURLWithPath: $0, isDirectory: true) }
            .flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil } ?? projectFolder
        var conversation = Conversation(agentID: agent.id, agentName: agent.definition.name, workingDirectory: folder)
        conversation.agentSessionID = session.id
        conversation.updated = session.updated
        conversation.savedTitle = session.title.isEmpty ? nil : session.title
        conversations.insert(conversation, at: 0)
        currentID = conversation.id
        reloadTranscript(of: conversation.id, from: session)
    }

    /// Reads a conversation's messages from its agent's log, unless Perch is running a turn in it.
    private func reloadTranscript(of id: UUID, from session: AgentSessionSummary) {
        let known = conversations.first { $0.id == id }?.turns.last?.id
        Task {
            // The name it's listed under: the end of a long session's log doesn't always repeat it.
            if let title = await library.title(of: session), let index = index(of: id) {
                conversations[index].savedTitle = title
            }
            let turns = await library.transcript(of: session)
            guard !turns.isEmpty, let index = index(of: id), !runtime.isRunning(id),
                  conversations[index].turns.last?.id == known else { return } // Nothing sent meanwhile.
            conversations[index].turns = turns
            conversations[index].updated = max(conversations[index].updated, session.updated)
        }
    }

    var current: Conversation? {
        conversations.first { $0.id == currentID }
    }

    /// The turn the closed notch previews: the latest one of the current conversation.
    var latestTurn: AgentTurn? { current?.turns.last }

    var isRunning: Bool { latestTurn?.phase.isActive ?? false }

    var canSend: Bool {
        agent != nil && !isRunning
            && (!draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !attachments.isEmpty)
    }

    /// Whether the closed notch should widen to show what the agent is doing.
    var showsPreview: Bool { closedPreview != nil }

    /// The conversation the closed notch shows at work: one waiting for approval first, then the one
    /// on screen if it's working, then any other that is.
    private var busyConversation: Conversation? {
        let waitingKey = runtime.approvals.pending.first?.sessionKey ?? runtime.approvals.questions.first?.sessionKey
        if let waitingKey, let id = UUID(uuidString: waitingKey),
           let waiting = conversations.first(where: { $0.id == id }) {
            return waiting
        }
        if let current, isRunning { return current }
        return conversations.first { runtime.isRunning($0.id) }
    }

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
        // Sending ends listening; what was heard is already in the message.
        if voice.isListening {
            voice.onTranscript = nil
            voice.onFinish = nil
            voice.stop()
        }
        // While the agent waits on a question, what's typed (or said) is the answer.
        if let question = currentQuestion {
            let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !typed.isEmpty else { return }
            draft = ""
            answer(question, typed)
            return
        }
        guard canSend, let agent, let command = agent.commandLine,
              let backend = AgentChatBackend(agentID: agent.id) else { return }
        let files = attachments.map(\.path)
        let typed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // Files sent on their own still need words for the agent and for the transcript.
        let prompt = typed.isEmpty ? Self.promptForAttachments(attachments) : typed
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
            replyEnded(in: id)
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
        showConversation(sessionKey: request.sessionKey)
    }

    private func showConversation(sessionKey: String) {
        guard let id = UUID(uuidString: sessionKey), index(of: id) != nil, id != currentID else { return }
        leaveConversation()
        currentID = id
        restoreDraft()
    }

    // MARK: - Questions

    /// Questions waiting across every conversation.
    var pendingQuestions: [UserQuestion] { runtime.approvals.questions }

    /// The question the conversation on screen is waiting on.
    var currentQuestion: UserQuestion? {
        guard let id = currentID else { return nil }
        return runtime.approvals.questions(for: id.uuidString).first
    }

    /// Whether what's typed can be sent as the answer to the question on screen.
    var canAnswer: Bool {
        currentQuestion != nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func answer(_ question: UserQuestion, _ text: String) {
        runtime.approvals.answer(question, text)
        if question.sessionKey == currentID?.uuidString { drive(.answeredOnScreen) }
    }

    func skip(_ question: UserQuestion) {
        runtime.approvals.skip(question)
        if question.sessionKey == currentID?.uuidString { drive(.answeredOnScreen) }
    }

    /// Shows the conversation a question belongs to.
    func showConversation(for question: UserQuestion) {
        showConversation(sessionKey: question.sessionKey)
    }

    /// Conversations with a turn running right now, newest first.
    var runningConversations: [Conversation] {
        conversations.filter { runtime.isRunning($0.id) }
    }

    /// Starts a new chat. Whatever was typed in the conversation being left stays with it.
    func newConversation() {
        declineSessionsElsewhere()
        guard currentID != nil else { return }
        leaveConversation()
        currentID = nil
        restoreDraft()
    }

    /// Before another conversation comes on screen: what was typed, or said so far, stays with the
    /// one being left. A voice command under way ends unsent, so it can't go to the wrong chat.
    private func leaveConversation() {
        endCall() // A call is with one conversation.
        voice.cancel()
        voice.onTranscript = nil
        stashDraft()
    }

    func open(_ conversation: Conversation) {
        guard conversation.id != currentID else { return }
        leaveConversation()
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
        changingPreview {
            unseenReplyID = nil
            unseenOutsideSessionID = nil
        }
        if let session = live.working.first { targetIfIdle(session) }
        sideDockDidOpen()
    }

    /// The side dock shows which agents are running and their models: read them again.
    func sideDockDidOpen() {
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
            notice = Notice(kind: .warning, text: "Only files and pictures can be attached")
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
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { attachments.removeAll { $0 == url } }
    }

    /// Files or pictures dropped on the notch. Finder files are attached as they are; pictures
    /// with no file of their own yet (dragged from Photos, a browser or a screenshot's floating
    /// thumbnail) are saved first. Returns whether the drop held anything that can be attached.
    func attachDropped(from pasteboard: NSPasteboard) -> Bool {
        if let files = Self.fileURLs(on: pasteboard) {
            attach(files)
            return true
        }
        // Promised files: the app they come from writes them once we say where.
        if let promises = pasteboard.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
           !promises.isEmpty, let folder = Self.freshAttachmentFolder() {
            for promise in promises {
                promise.receivePromisedFiles(atDestination: folder, options: [:], operationQueue: Self.promiseQueue) { [weak self] url, error in
                    Task { @MainActor [weak self] in
                        self?.attach([error == nil ? url : URL(string: "about:blank")!])
                    }
                }
            }
            return true
        }
        if let image = NSImage(pasteboard: pasteboard), let url = Self.savePicture(image, named: "Dropped image") {
            attach([url])
            return true
        }
        // A web link or some text: say so rather than nothing happening.
        attach([URL(string: "about:blank")!])
        return false
    }

    private static let promiseQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private static func fileURLs(on pasteboard: NSPasteboard) -> [URL]? {
        let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return files?.isEmpty == false ? files : nil
    }

    /// ⌘V in the notch: attaches copied files, or a copied picture (a screenshot taken to the
    /// clipboard). Returns false when there's only text, which the input pastes as usual.
    func attachFromPasteboard(_ pasteboard: NSPasteboard = .general) -> Bool {
        if let files = Self.fileURLs(on: pasteboard) {
            attach(files)
            return true
        }
        guard pasteboard.string(forType: .string) == nil,
              let image = NSImage(pasteboard: pasteboard),
              let url = Self.savePicture(image, named: "Pasted image") else { return false }
        attach([url])
        return true
    }

    /// The words sent with files the user attached without typing anything.
    static func promptForAttachments(_ urls: [URL]) -> String {
        let pictures = urls.filter { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
        switch (urls.count, pictures.count) {
        case (1, 1): return "Take a look at the attached image."
        case (_, let count) where count == urls.count: return "Take a look at the attached images."
        case (1, _): return "Take a look at the attached file."
        default: return "Take a look at the attached files."
        }
    }

    // MARK: Saving dropped and pasted pictures

    /// Where pictures without a file of their own are kept so the agent can open them: NOTCHY's
    /// caches folder on this Mac, one folder per picture so names never clash.
    nonisolated private static func freshAttachmentFolder() -> URL? {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let folder = caches.appending(path: "NOTCHY/Attachments/\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            return folder
        } catch {
            return nil
        }
    }

    private static func savePicture(_ image: NSImage, named name: String) -> URL? {
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]),
              let folder = freshAttachmentFolder() else { return nil }
        let stamp = Date.now.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).second(.twoDigits))
        let url = folder.appending(path: "\(name) \(stamp.replacingOccurrences(of: ":", with: ".")).png")
        do {
            try png.write(to: url)
            return url
        } catch {
            return nil
        }
    }

    func chooseAttachments() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.message = "Attach files for \(agent?.definition.name ?? "the agent") to look at"
        panel.prompt = "Attach"
        panel.directoryURL = projectFolder
        if runPicker(panel) { attach(panel.urls) }
    }

    /// Returns whether a folder was chosen.
    @discardableResult
    func chooseProjectFolder() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Use Folder"
        panel.message = "Choose the project \(agent?.definition.name ?? "the agent") should work in"
        panel.directoryURL = projectFolder
        guard runPicker(panel), let url = panel.url else { return false }
        setProjectFolder(url)
        return true
    }

    /// Shows a file or folder picker over the notch, which stays open under it. Returns whether something was chosen.
    private func runPicker(_ panel: NSOpenPanel) -> Bool {
        isShowingPicker = true
        defer { isShowingPicker = false }
        NSApp.activate()
        // `runModal` puts the picker at its own level, under the notch, so it's raised once that has run.
        RunLoop.main.perform(inModes: [.modalPanel]) {
            MainActor.assumeIsolated { panel.level = .overNotch }
        }
        return panel.runModal() == .OK
    }

    func setProjectFolder(_ url: URL) {
        projectFolder = url
        recentFolders.removeAll { $0.standardizedFileURL == url.standardizedFileURL }
        recentFolders.insert(url, at: 0)
        recentFolders = Array(recentFolders.prefix(6))
        defaults.set(url.path, forKey: Self.folderKey)
        defaults.set(recentFolders.map(\.path), forKey: Self.recentFoldersKey)
        // The agent's working folder is part of a conversation; a new folder means a new one.
        newConversation()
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
                startedHere.insert(id)
            }
            conversations[index].agentSessionID = id
            if conversationID == currentID {
                noteCurrentIdentity()
                rememberCurrentSession()
            }
        }
        let wasActive = conversations[index].turns[turnIndex].phase.isActive
        conversations[index].turns[turnIndex].apply(event)
        if wasActive, !conversations[index].turns[turnIndex].phase.isActive {
            conversations[index].updated = .now
            replyEnded(in: conversationID)
        }
        // In a call, what needs the user is said aloud.
        // The reply is said sentence by sentence as it arrives, not when the turn is over.
        if wasActive, conversationID == currentID, call != nil {
            followSpoken(conversations[index].turns[turnIndex].id)
            switch event {
            case let .textDelta(delta):
                sayMeanwhile(spoken.feed(delta))
            case .textBlockStarted:
                sayMeanwhile(spoken.startBlock())
            case let .stepStarted(id, title, kind, detail):
                sayMeanwhile(spoken.flush())
                // When the agent doesn't say what it is doing, Perch does.
                if Self.narratorOn, call?.stage == .working,
                   let line = narration.stepBegan(AgentStep(id: id, title: title, kind: kind, detail: detail), at: .now) {
                    drive(.saying(line))
                }
            case let .questionAsked(question):
                sayMeanwhile(spoken.flush())
                drive(.question(SpokenText.question(question)))
            case let .approvalRequested(request):
                sayMeanwhile(spoken.flush())
                if !runtime.approvals.autoApprove() { drive(.notice(SpokenText.approval(request))) }
            default:
                break
            }
        }
    }

    /// Tells the closed notch there's something to see.
    private func replyEnded(in id: UUID) {
        if id == currentID, call != nil, let turn = conversations.first(where: { $0.id == id })?.turns.last {
            followSpoken(turn.id)
            narration.turnEnded()
            let ending = spoken.end(of: turn)
            if ending.leftUnsaid, let narrator {
                // More was written than was read out: the narrator says what it comes to, in
                // place of "The rest is in Perch". The floor goes to the user after that.
                sayMeanwhile(ending.last)
                let said = spoken.saidAloud, answer = turn.answer, turnID = turn.id
                Task { @MainActor [weak self] in
                    let summary = await narrator.ask(NarratorPrompts.summary(of: answer, alreadySaid: said)).map(NarratorPrompts.spoken)
                    guard let self, self.call != nil, self.spokenTurnID == turnID, !self.isRunning else { return }
                    self.drive(.turnEnded(summary.flatMap { $0.isEmpty ? nil : $0 } ?? ending.closing ?? ""))
                }
            } else {
                drive(.turnEnded(ending.text))
            }
        }
        changingPreview { unseenReplyID = id }
        // "Done" shows in the closed notch for a moment, then the notch settles back.
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(Self.doneShowsFor))
            guard let self, self.unseenReplyID == id else { return }
            self.changingPreview { self.unseenReplyID = nil }
        }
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
