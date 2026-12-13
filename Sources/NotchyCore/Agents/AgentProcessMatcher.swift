/// One process, as listed from the kernel.
public struct RunningProcess: Hashable, Sendable {
    public let pid: Int32
    public let parentPID: Int32
    public let executablePath: String?
    public let arguments: [String]

    public init(pid: Int32, parentPID: Int32, executablePath: String?, arguments: [String]) {
        self.pid = pid
        self.parentPID = parentPID
        self.executablePath = executablePath
        self.arguments = arguments
    }
}

/// A CLI agent session: the top process of one running agent.
public struct AgentSession: Hashable, Sendable {
    public let pid: Int32
    /// What it runs inside, when it can be told from the binary's location ("VS Code", "Cursor").
    /// `nil` for a CLI started from a terminal.
    public let host: String?
}

/// Finds an agent's CLI sessions among running processes.
public enum AgentProcessMatcher {
    /// Runtimes that launch script-based CLIs: `node /path/to/codex.js` and the like.
    static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3", "ruby"]

    /// Editor extensions that bundle an agent's CLI, recognised by their install folder.
    static let extensionHosts: [(marker: String, name: String)] = [
        ("/.vscode/extensions/", "VS Code"),
        ("/.vscode-insiders/extensions/", "VS Code Insiders"),
        ("/.cursor/extensions/", "Cursor"),
        ("/.windsurf/extensions/", "Windsurf"),
        ("/.antigravity/extensions/", "Antigravity"),
        ("/.kiro/extensions/", "Kiro"),
    ]

    /// The agent's CLI sessions, one per running agent rather than one per process: a CLI
    /// whose wrapper starts a native binary (as Codex does) counts once.
    ///
    /// Processes inside the agent's own app bundle are left out. They belong to the app
    /// (the Codex app runs a bundled `codex`, for example), which is reported separately.
    public static func sessions(of agent: DetectedAgent, in processes: [RunningProcess]) -> [AgentSession] {
        let appPaths = agent.apps.map { $0.path.hasSuffix("/") ? $0.path : $0.path + "/" }
        let matching = processes.filter { process in
            guard isAgentProcess(process, agent: agent) else { return false }
            guard let executable = process.executablePath else { return true }
            return !appPaths.contains(where: executable.hasPrefix)
        }
        let matchingPIDs = Set(matching.map(\.pid))
        return matching
            .filter { !matchingPIDs.contains($0.parentPID) }
            .sorted { $0.pid < $1.pid }
            .map { AgentSession(pid: $0.pid, host: host(of: $0)) }
    }

    static func isAgentProcess(_ process: RunningProcess, agent: DetectedAgent) -> Bool {
        let names = Set(agent.definition.commandNames)
        guard !names.isEmpty else { return false }

        // The installed binary itself, even when its file name is a version number
        // (Claude Code's native installer links ~/.local/bin/claude to versions/2.1.x).
        if let resolved = agent.commandLine?.resolvedPath, process.executablePath == resolved {
            return true
        }

        let executableName = process.executablePath.map(basename)
        let argv0Name = process.arguments.first.map(basename)
        // Names are compared case-sensitively, so a CLI named `claude` does not match an app
        // process named `Claude`.
        if let executableName, names.contains(executableName) { return true }
        if let argv0Name, names.contains(argv0Name) { return true }

        let isInterpreter = [executableName, argv0Name].contains { name in
            guard let name else { return false }
            return interpreters.contains(name) || name.hasPrefix("python3.")
        }
        guard isInterpreter, process.arguments.count > 1 else { return false }

        let script = process.arguments[1]
        if names.contains(basename(script)) { return true }
        if let resolved = agent.commandLine?.resolvedPath, script == resolved { return true }
        return agent.definition.packageMarkers.contains { script.contains("/\($0)/") }
    }

    static func host(of process: RunningProcess) -> String? {
        let path = process.executablePath ?? process.arguments.first ?? ""
        return extensionHosts.first { path.contains($0.marker) }?.name
    }

    static func basename(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }
}
