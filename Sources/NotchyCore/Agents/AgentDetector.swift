/// A CLI found on the PATH.
public struct CommandInstall: Hashable, Sendable {
    /// Where it was found, e.g. `~/.local/bin/claude` (expanded). This is what gets run.
    public let path: String
    /// The file it resolves to after following symlinks.
    public let resolvedPath: String

    public init(path: String, resolvedPath: String) {
        self.path = path
        self.resolvedPath = resolvedPath
    }
}

/// A desktop app found through Launch Services.
public struct AppInstall: Hashable, Sendable {
    /// Path of the `.app` bundle.
    public let path: String
    public let bundleIdentifier: String
    /// Name as it appears in Finder, e.g. "ChatGPT" for the Codex app.
    public let name: String
    public let version: String?

    public init(path: String, bundleIdentifier: String, name: String, version: String?) {
        self.path = path
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        self.version = version
    }
}

/// What was found on this Mac for one agent.
public struct DetectedAgent: Identifiable, Hashable, Sendable {
    public let definition: AgentDefinition
    public let commandLine: CommandInstall?
    public let apps: [AppInstall]
    /// The first of the agent's data folders that exists.
    public let dataDirectory: String?

    public var id: String { definition.id }

    /// Installed means something runnable is present. A data folder alone may be left over
    /// from an agent that has since been uninstalled.
    public var isInstalled: Bool { commandLine != nil || !apps.isEmpty }

    public init(definition: AgentDefinition, commandLine: CommandInstall?, apps: [AppInstall], dataDirectory: String?) {
        self.definition = definition
        self.commandLine = commandLine
        self.apps = apps
        self.dataDirectory = dataDirectory
    }
}

/// Everything the detector needs from the system, so tests can stand in a fake Mac.
public protocol AgentDetectionEnvironment: Sendable {
    var homeDirectory: String { get }
    func environmentValue(_ key: String) -> String?
    func isExecutableFile(_ path: String) -> Bool
    func isDirectory(_ path: String) -> Bool
    func resolvingSymlinks(_ path: String) -> String
    func applications(bundleIdentifier: String) -> [AppInstall]
}

/// Looks for agents. It only checks whether files exist: it never runs an agent, and never
/// reads inside an agent's data folder.
public struct AgentDetector: Sendable {
    public let environment: any AgentDetectionEnvironment
    /// Directories to search for CLIs, in priority order (see `ExecutableSearchPath`).
    public let searchPath: [String]

    public init(environment: any AgentDetectionEnvironment, searchPath: [String]) {
        self.environment = environment
        self.searchPath = searchPath
    }

    public func detectAll(_ catalog: [AgentDefinition] = AgentDefinition.catalog) -> [DetectedAgent] {
        catalog.map(detect)
    }

    public func detect(_ definition: AgentDefinition) -> DetectedAgent {
        DetectedAgent(
            definition: definition,
            commandLine: findCommand(definition.commandNames),
            apps: findApps(definition.bundleIdentifiers),
            dataDirectory: findDataDirectory(definition)
        )
    }

    /// The first match on the search path wins, as it would in a shell.
    private func findCommand(_ names: [String]) -> CommandInstall? {
        for directory in searchPath {
            for name in names {
                let path = directory.hasSuffix("/") ? directory + name : directory + "/" + name
                if environment.isExecutableFile(path) {
                    return CommandInstall(path: path, resolvedPath: environment.resolvingSymlinks(path))
                }
            }
        }
        return nil
    }

    private func findApps(_ bundleIdentifiers: [String]) -> [AppInstall] {
        var seen = Set<String>()
        return bundleIdentifiers
            .flatMap(environment.applications(bundleIdentifier:))
            .filter { seen.insert($0.path).inserted }
    }

    private func findDataDirectory(_ definition: AgentDefinition) -> String? {
        var candidates: [String] = []
        if let key = definition.dataDirectoryEnvironmentKey,
           let value = environment.environmentValue(key), !value.isEmpty {
            candidates.append(value)
        }
        candidates += definition.dataDirectories
        return candidates
            .map { ExecutableSearchPath.expandingTilde($0, home: environment.homeDirectory) }
            .first(where: environment.isDirectory)
    }
}
