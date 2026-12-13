import Testing
@testable import NotchyCore

private func agent(_ id: String, cli: CommandInstall? = nil, apps: [AppInstall] = []) -> DetectedAgent {
    DetectedAgent(definition: AgentDefinition.catalog.first { $0.id == id }!,
                  commandLine: cli, apps: apps, dataDirectory: nil)
}

private func process(_ pid: Int32, parent: Int32 = 1, _ executable: String?, _ arguments: [String]) -> RunningProcess {
    RunningProcess(pid: pid, parentPID: parent, executablePath: executable, arguments: arguments)
}

private let claude = agent("claude-code", cli: CommandInstall(
    path: "/Users/me/.local/bin/claude",
    resolvedPath: "/Users/me/.local/share/claude/versions/2.1.333"
))

@Test func nativeCLINamedByVersionIsRecognisedByItsResolvedPath() {
    let sessions = AgentProcessMatcher.sessions(of: claude, in: [
        process(10, "/Users/me/.local/share/claude/versions/2.1.333", ["/Users/me/.local/share/claude/versions/2.1.333"]),
    ])
    #expect(sessions == [AgentSession(pid: 10, host: nil)])
}

@Test func cliIsRecognisedByArgv0() {
    let sessions = AgentProcessMatcher.sessions(of: claude, in: [
        process(11, "/opt/elsewhere/2.0.0", ["claude", "--resume"]),
    ])
    #expect(sessions.map(\.pid) == [11])
}

@Test func cliBundledInAnEditorExtensionIsASessionHostedByThatEditor() {
    let sessions = AgentProcessMatcher.sessions(of: claude, in: [
        process(12, "/Users/me/.vscode/extensions/anthropic.claude-code-2.1.346-darwin-arm64/resources/native-binary/claude",
                ["claude", "--output-format", "stream-json"]),
    ])
    #expect(sessions == [AgentSession(pid: 12, host: "VS Code")])
}

@Test func nodeLaunchedCLIIsRecognisedByItsScript() {
    let codex = agent("codex", cli: CommandInstall(
        path: "/Users/me/.local/bin/codex",
        resolvedPath: "/Users/me/.local/lib/node_modules/@openai/codex/bin/codex.js"
    ))
    let byName = process(20, "/usr/local/bin/node", ["node", "/Users/me/.local/bin/codex"])
    let byPackage = process(21, "/usr/local/bin/node", ["node", "/somewhere/node_modules/@openai/codex/bin/run.js"])
    #expect(AgentProcessMatcher.sessions(of: codex, in: [byName, byPackage]).map(\.pid) == [20, 21])
}

@Test func wrapperAndTheNativeBinaryItStartsCountAsOneSession() {
    let codex = agent("codex", cli: CommandInstall(path: "/Users/me/.local/bin/codex", resolvedPath: "/x/codex.js"))
    let sessions = AgentProcessMatcher.sessions(of: codex, in: [
        process(30, parent: 1, "/usr/local/bin/node", ["node", "/Users/me/.local/bin/codex"]),
        process(31, parent: 30, "/x/node_modules/@openai/codex-darwin-arm64/vendor/codex", ["codex"]),
        process(40, parent: 1, "/usr/local/bin/node", ["node", "/Users/me/.local/bin/codex"]),
    ])
    #expect(sessions.map(\.pid) == [30, 40])
}

@Test func binaryInsideTheAgentsOwnAppBelongsToTheAppNotTheCLI() {
    let codex = agent("codex", apps: [AppInstall(path: "/Applications/ChatGPT.app", bundleIdentifier: "com.openai.codex",
                                                 name: "ChatGPT", version: nil)])
    let sessions = AgentProcessMatcher.sessions(of: codex, in: [
        process(50, "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex", ["codex", "app-server"]),
    ])
    #expect(sessions.isEmpty)
}

@Test func unrelatedProcessesDoNotMatch() {
    let sessions = AgentProcessMatcher.sessions(of: claude, in: [
        process(60, "/Applications/Claude.app/Contents/MacOS/Claude", ["/Applications/Claude.app/Contents/MacOS/Claude"]),
        process(61, "/bin/zsh", ["/bin/zsh", "-c", "claude --version"]),
        process(62, "/usr/local/bin/node", ["node", "/Users/me/project/server.js"]),
        process(63, "/usr/bin/grep", ["grep", "claude"]),
        process(64, nil, []),
    ])
    #expect(sessions.isEmpty)
}

@Test func appOnlyAgentHasNoCLISessions() {
    let antigravity = agent("antigravity")
    let sessions = AgentProcessMatcher.sessions(of: antigravity, in: [
        process(70, "/Applications/Antigravity.app/Contents/MacOS/Electron", ["Antigravity"]),
    ])
    #expect(sessions.isEmpty)
}
