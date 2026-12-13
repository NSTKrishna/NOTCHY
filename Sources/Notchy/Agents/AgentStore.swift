import AppKit
import Observation
import NotchyCore

/// What NOTCHY knows about the coding agents on this Mac, and which one the notch should use.
///
/// Every installed agent is shown unless the user hides it in Settings. For shown agents NOTCHY
/// may ask the CLI for its version, check for running sessions, and read session logs (for the
/// notch's History and Folders pages). The notch talks to the most active agent: one with a
/// session running now, otherwise the one used most recently.
@MainActor
@Observable
final class AgentStore {
    /// An enabled agent's live state.
    struct Activity: Equatable {
        var sessions: [AgentSession] = []
        /// Names of the agent's desktop apps that are open.
        var openApps: [String] = []
        var isActive: Bool { !sessions.isEmpty || !openApps.isEmpty }
    }

    /// Every agent in the catalog, in catalog order, with what was found for it.
    private(set) var agents: [DetectedAgent] = []
    /// Agents the user has hidden from the notch in Settings.
    private(set) var hiddenIDs: Set<String>
    /// When each agent was last used, from its newest session log.
    private(set) var lastUsed: [String: Date] = [:]
    private(set) var activity: [String: Activity] = [:]
    private(set) var hasScanned = false
    private(set) var isScanning = false
    private(set) var lastScan: Date?

    /// `--version` results, keyed by the CLI's resolved path so an update is noticed.
    private var versionsByBinary: [String: String] = [:]
    /// What each installed CLI supports, from its own `--help`, keyed by resolved binary path.
    private var capabilitiesByBinary: [String: ProviderCapabilities] = [:]
    /// Where CLIs are looked for; also the PATH agents are run with, so script-based CLIs find `node`.
    private(set) var searchPath: [String] = []
    private var activityTask: Task<Void, Never>?
    private var liveTask: Task<Void, Never>?
    private var workspaceObservers: [NSObjectProtocol] = []

    private let defaults: UserDefaults
    private static let hiddenKey = "hiddenAgentIDs"
    private static let liveInterval: Duration = .seconds(2)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hiddenIDs = Set(defaults.stringArray(forKey: Self.hiddenKey) ?? [])

        // Agent apps opening or quitting show up at once rather than on the next poll.
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshActivity() }
            })
        }
    }

    // MARK: - Derived lists

    var installed: [DetectedAgent] { agents.filter(\.isInstalled) }
    var notInstalled: [DetectedAgent] { agents.filter { !$0.isInstalled } }
    var enabledAgents: [DetectedAgent] { installed.filter { !hiddenIDs.contains($0.id) } }

    func isEnabled(_ agent: DetectedAgent) -> Bool { !hiddenIDs.contains(agent.id) }

    /// Shown agents the notch can chat with (a CLI NOTCHY knows how to drive), most active first:
    /// running ones, then by when they were last used.
    var chatCapable: [DetectedAgent] {
        enabledAgents
            .filter { $0.commandLine != nil && AgentChatBackend(agentID: $0.id) != nil }
            .sorted { lhs, rhs in
                let (a, b) = (isRunning(lhs), isRunning(rhs))
                if a != b { return a }
                return (lastUsed[lhs.id] ?? .distantPast) > (lastUsed[rhs.id] ?? .distantPast)
            }
    }

    /// The agent the notch uses unless the user switches: the most active one.
    var mostActiveAgent: DetectedAgent? { chatCapable.first }

    /// A session of this agent is running right now (in a terminal or an editor).
    func isRunning(_ agent: DetectedAgent) -> Bool { activity[agent.id]?.isActive ?? false }

    /// What the agent's installed CLI supports. Until detection has run, only the basics.
    func capabilities(of agent: DetectedAgent) -> ProviderCapabilities? {
        guard let backend = AgentChatBackend(agentID: agent.id) else { return nil }
        return agent.commandLine.flatMap { capabilitiesByBinary[$0.resolvedPath] } ?? .baseline(for: backend)
    }

    /// What the agent's CLI supports, detecting it first if that hasn't happened yet, so a turn
    /// never starts with less than the installed version offers.
    func resolvedCapabilities(of agent: DetectedAgent) async -> ProviderCapabilities? {
        guard let backend = AgentChatBackend(agentID: agent.id) else { return nil }
        guard let command = agent.commandLine else { return .baseline(for: backend) }
        if let known = capabilitiesByBinary[command.resolvedPath] { return known }
        let path = searchPath
        let detected = await Task.detached(priority: .userInitiated) {
            CommandCapabilities.detect(backend, command: command, searchPath: path)
        }.value
        capabilitiesByBinary[command.resolvedPath] = detected
        return detected
    }

    /// Reads each chat-capable CLI's `--help` once per binary, in the background.
    private func refreshCapabilities() {
        let missing = chatCapable.compactMap { agent -> (AgentChatBackend, CommandInstall)? in
            guard let backend = AgentChatBackend(agentID: agent.id), let command = agent.commandLine,
                  capabilitiesByBinary[command.resolvedPath] == nil else { return nil }
            return (backend, command)
        }
        guard !missing.isEmpty else { return }
        let path = searchPath
        Task {
            for (backend, command) in missing {
                let detected = await Task.detached(priority: .utility) {
                    CommandCapabilities.detect(backend, command: command, searchPath: path)
                }.value
                capabilitiesByBinary[command.resolvedPath] = detected
            }
        }
    }

    func version(of agent: DetectedAgent) -> String? {
        agent.commandLine.flatMap { versionsByBinary[$0.resolvedPath] }
    }

    func activity(of agent: DetectedAgent) -> Activity {
        activity[agent.id] ?? Activity()
    }

    // MARK: - User choices

    /// Shows or hides an agent in the notch.
    func setEnabled(_ enabled: Bool, for agent: DetectedAgent) {
        if enabled { hiddenIDs.remove(agent.id) } else { hiddenIDs.insert(agent.id) }
        defaults.set(hiddenIDs.sorted(), forKey: Self.hiddenKey)
        if enabled {
            refreshVersions()
            refreshActivity()
        } else {
            activity[agent.id] = nil
        }
    }

    /// Reads when each agent was last used from the newest of its session logs. Cheap: it only
    /// lists files and their dates.
    func refreshLastUsed() {
        let agents = enabledAgents.compactMap { agent in agent.dataDirectory.map { (agent.id, $0) } }
        Task {
            let dates = await Task.detached(priority: .utility) {
                Dictionary(uniqueKeysWithValues: agents.compactMap { id, folder in
                    AgentSessionLog.lastActivity(agentID: id, dataDirectory: folder).map { (id, $0) }
                })
            }.value
            if dates != lastUsed { lastUsed = dates }
        }
    }

    /// Brings everything the notch decides from up to date: called as it opens.
    func refreshForNotch() {
        rescanIfStale()
        refreshActivity()
        refreshLastUsed()
    }

    // MARK: - Scanning

    /// Looks for every agent again. The login shell's PATH is read on the first scan, or
    /// again when `rereadShellPath` is set (after the user installs something new).
    func rescan(rereadShellPath: Bool = false) async {
        // A scan already running: wait for its result rather than returning before agents are known.
        if let scan = currentScan {
            await scan.value
            return
        }
        let scan = Task { await performScan(rereadShellPath: rereadShellPath) }
        currentScan = scan
        await scan.value
        currentScan = nil
    }

    @ObservationIgnored private var currentScan: Task<Void, Never>?

    private func performScan(rereadShellPath: Bool) async {
        isScanning = true
        defer { isScanning = false }

        let knownPath = rereadShellPath ? [] : searchPath
        let (path, found) = await Task.detached(priority: .userInitiated) {
            let environment = SystemDetectionEnvironment()
            let path = knownPath.isEmpty
                ? ExecutableSearchPath.build(
                    loginShellPath: LoginShell.path(),
                    processPath: ProcessInfo.processInfo.environment["PATH"],
                    home: environment.homeDirectory,
                    nvmNodeVersions: environment.nvmNodeVersions())
                : knownPath
            return (path, AgentDetector(environment: environment, searchPath: path).detectAll())
        }.value

        searchPath = path
        agents = found
        hasScanned = true
        lastScan = .now
        refreshVersions()
        refreshCapabilities()
        refreshActivity()
        refreshLastUsed()
    }

    /// Rescans unless the last scan was very recent. Cheap: file checks only.
    func rescanIfStale(olderThan interval: TimeInterval = 15) {
        guard !isScanning, (lastScan.map { Date.now.timeIntervalSince($0) > interval } ?? true) else { return }
        Task { await rescan() }
    }

    /// Asks each enabled CLI for its version, once per installed binary.
    private func refreshVersions() {
        let missing = enabledAgents.compactMap(\.commandLine)
            .filter { versionsByBinary[$0.resolvedPath] == nil }
        guard !missing.isEmpty else { return }
        let path = searchPath
        Task {
            for command in missing {
                let version = await Task.detached(priority: .utility) {
                    CommandVersion.of(command, searchPath: path)
                }.value
                if let version { versionsByBinary[command.resolvedPath] = version }
            }
        }
    }

    // MARK: - Activity

    /// Checks which enabled agents are running. Disabled agents are never looked at.
    func refreshActivity() {
        let targets = enabledAgents
        guard !targets.isEmpty else {
            activity = [:]
            return
        }
        guard activityTask == nil else { return } // One check at a time.

        let openApps = NSWorkspace.shared.runningApplications.compactMap { app -> (String, String)? in
            guard let id = app.bundleIdentifier else { return nil }
            return (id, app.localizedName ?? id)
        }
        let needsProcesses = targets.contains { !$0.definition.commandNames.isEmpty }

        activityTask = Task {
            let processes = needsProcesses
                ? await Task.detached(priority: .utility) { ProcessList.snapshot() }.value
                : []
            var updated: [String: Activity] = [:]
            for agent in targets {
                updated[agent.id] = Activity(
                    sessions: AgentProcessMatcher.sessions(of: agent, in: processes),
                    openApps: openApps
                        .filter { agent.definition.bundleIdentifiers.contains($0.0) }
                        .map(\.1)
                )
            }
            // An agent may have been hidden while the check ran.
            updated = updated.filter { !hiddenIDs.contains($0.key) }
            if updated != activity { activity = updated }
            activityTask = nil
        }
    }

    /// While Settings is open, keep its view of running agents current.
    func setLiveUpdates(_ live: Bool) {
        liveTask?.cancel()
        liveTask = nil
        guard live else { return }
        rescanIfStale()
        refreshActivity()
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.liveInterval)
                guard !Task.isCancelled else { return }
                self?.refreshActivity()
            }
        }
    }
}
