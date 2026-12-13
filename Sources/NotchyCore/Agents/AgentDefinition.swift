/// A coding agent NOTCHY knows how to look for, and the traces it leaves on a Mac.
///
/// Adding an agent is a matter of adding an entry to `AgentDefinition.catalog`.
public struct AgentDefinition: Identifiable, Hashable, Sendable {
    /// Stable identifier; it is what the user's enable/disable choice is saved under.
    public let id: String
    public let name: String
    /// Executable names to look for on the PATH, e.g. `claude`.
    public let commandNames: [String]
    /// Bundle identifiers of the agent's desktop apps, looked up through Launch Services.
    public let bundleIdentifiers: [String]
    /// Folders the agent keeps its settings and history in, `~`-relative.
    public let dataDirectories: [String]
    /// Environment variable that moves the data folder (e.g. `CODEX_HOME`), if the agent has one.
    public let dataDirectoryEnvironmentKey: String?
    /// npm package names that show up in the arguments of a CLI started through `node`.
    public let packageMarkers: [String]

    public init(
        id: String,
        name: String,
        commandNames: [String] = [],
        bundleIdentifiers: [String] = [],
        dataDirectories: [String] = [],
        dataDirectoryEnvironmentKey: String? = nil,
        packageMarkers: [String] = []
    ) {
        self.id = id
        self.name = name
        self.commandNames = commandNames
        self.bundleIdentifiers = bundleIdentifiers
        self.dataDirectories = dataDirectories
        self.dataDirectoryEnvironmentKey = dataDirectoryEnvironmentKey
        self.packageMarkers = packageMarkers
    }
}

extension AgentDefinition {
    /// Every agent NOTCHY looks for, in the order they are listed in Settings.
    public static let catalog: [AgentDefinition] = [
        AgentDefinition(
            id: "claude-code",
            name: "Claude Code",
            commandNames: ["claude"],
            bundleIdentifiers: ["com.anthropic.claudefordesktop"],
            dataDirectories: ["~/.claude"],
            dataDirectoryEnvironmentKey: "CLAUDE_CONFIG_DIR",
            packageMarkers: ["@anthropic-ai/claude-code"]
        ),
        AgentDefinition(
            id: "codex",
            name: "Codex",
            commandNames: ["codex"],
            // The OpenAI desktop app with Codex; on disk it may be named "ChatGPT" or "Codex".
            bundleIdentifiers: ["com.openai.codex"],
            dataDirectories: ["~/.codex"],
            dataDirectoryEnvironmentKey: "CODEX_HOME",
            packageMarkers: ["@openai/codex"]
        ),
        AgentDefinition(
            id: "gemini-cli",
            name: "Gemini CLI",
            commandNames: ["gemini"],
            dataDirectories: ["~/.gemini"],
            packageMarkers: ["@google/gemini-cli"]
        ),
        AgentDefinition(
            id: "cursor",
            name: "Cursor",
            commandNames: ["cursor-agent"],
            bundleIdentifiers: ["com.todesktop.230313mzl4w4u92"],
            dataDirectories: ["~/.cursor"]
        ),
        AgentDefinition(
            id: "antigravity",
            name: "Antigravity",
            bundleIdentifiers: ["com.google.antigravity", "com.google.antigravity-ide"],
            dataDirectories: ["~/.gemini/antigravity"]
        ),
        AgentDefinition(
            id: "opencode",
            name: "OpenCode",
            commandNames: ["opencode"],
            dataDirectories: ["~/.local/share/opencode", "~/.config/opencode"],
            packageMarkers: ["opencode-ai"]
        ),
        AgentDefinition(
            id: "copilot-cli",
            name: "GitHub Copilot CLI",
            commandNames: ["copilot"],
            dataDirectories: ["~/.copilot"],
            packageMarkers: ["@github/copilot"]
        ),
        AgentDefinition(
            id: "windsurf",
            name: "Windsurf",
            bundleIdentifiers: ["com.exafunction.windsurf"],
            dataDirectories: ["~/.codeium/windsurf"]
        ),
        AgentDefinition(
            id: "amp",
            name: "Amp",
            commandNames: ["amp"],
            dataDirectories: ["~/.config/amp"],
            packageMarkers: ["@sourcegraph/amp"]
        ),
        AgentDefinition(
            id: "qwen-code",
            name: "Qwen Code",
            commandNames: ["qwen"],
            dataDirectories: ["~/.qwen"],
            packageMarkers: ["@qwen-code/qwen-code"]
        ),
        AgentDefinition(
            id: "factory-droid",
            name: "Factory Droid",
            commandNames: ["droid"],
            dataDirectories: ["~/.factory"]
        ),
        AgentDefinition(
            id: "aider",
            name: "Aider",
            commandNames: ["aider"]
        ),
        AgentDefinition(
            id: "goose",
            name: "Goose",
            commandNames: ["goose"],
            dataDirectories: ["~/.config/goose"]
        ),
    ]
}
