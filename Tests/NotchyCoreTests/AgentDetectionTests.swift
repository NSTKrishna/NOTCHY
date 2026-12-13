import Testing
@testable import NotchyCore

/// A pretend Mac: a set of executable files, directories, symlinks and installed apps.
private struct FakeMac: AgentDetectionEnvironment {
    var homeDirectory = "/Users/me"
    var environment: [String: String] = [:]
    var executables: Set<String> = []
    var directories: Set<String> = []
    var symlinks: [String: String] = [:]
    var apps: [String: [AppInstall]] = [:]

    func environmentValue(_ key: String) -> String? { environment[key] }
    func isExecutableFile(_ path: String) -> Bool { executables.contains(path) }
    func isDirectory(_ path: String) -> Bool { directories.contains(path) }
    func resolvingSymlinks(_ path: String) -> String { symlinks[path] ?? path }
    func applications(bundleIdentifier: String) -> [AppInstall] { apps[bundleIdentifier] ?? [] }
}

private func definition(_ id: String) -> AgentDefinition {
    AgentDefinition.catalog.first { $0.id == id }!
}

private let codexApp = AppInstall(path: "/Applications/ChatGPT.app", bundleIdentifier: "com.openai.codex",
                                  name: "ChatGPT", version: "26.1111")

// MARK: - Catalog

@Test func catalogIdentifiersAreUnique() {
    let ids = AgentDefinition.catalog.map(\.id)
    #expect(Set(ids).count == ids.count)
}

@Test func everyCatalogAgentCanBeFound() {
    for agent in AgentDefinition.catalog {
        #expect(!agent.commandNames.isEmpty || !agent.bundleIdentifiers.isEmpty, "\(agent.name) has nothing to look for")
    }
}

// MARK: - Detection

@Test func findsACLIOnTheSearchPathAndFollowsItsSymlink() {
    var mac = FakeMac()
    mac.executables = ["/Users/me/.local/bin/claude"]
    mac.symlinks = ["/Users/me/.local/bin/claude": "/Users/me/.local/share/claude/versions/2.1.333"]
    mac.directories = ["/Users/me/.claude"]

    let found = AgentDetector(environment: mac, searchPath: ["/opt/homebrew/bin", "/Users/me/.local/bin"])
        .detect(definition("claude-code"))

    #expect(found.isInstalled)
    #expect(found.commandLine == CommandInstall(path: "/Users/me/.local/bin/claude",
                                                resolvedPath: "/Users/me/.local/share/claude/versions/2.1.333"))
    #expect(found.apps.isEmpty)
    #expect(found.dataDirectory == "/Users/me/.claude")
}

@Test func earlierSearchPathEntryWinsLikeAShell() {
    var mac = FakeMac()
    mac.executables = ["/opt/homebrew/bin/codex", "/Users/me/.local/bin/codex"]
    let found = AgentDetector(environment: mac, searchPath: ["/Users/me/.local/bin", "/opt/homebrew/bin"])
        .detect(definition("codex"))
    #expect(found.commandLine?.path == "/Users/me/.local/bin/codex")
}

@Test func findsADesktopAppByBundleIdentifierWhateverItsName() {
    var mac = FakeMac()
    mac.apps = ["com.openai.codex": [codexApp]]
    let found = AgentDetector(environment: mac, searchPath: []).detect(definition("codex"))
    #expect(found.isInstalled)
    #expect(found.commandLine == nil)
    #expect(found.apps == [codexApp])
}

@Test func aLeftoverDataFolderAloneIsNotAnInstall() {
    var mac = FakeMac()
    mac.directories = ["/Users/me/.gemini"]
    let found = AgentDetector(environment: mac, searchPath: ["/usr/local/bin"]).detect(definition("gemini-cli"))
    #expect(!found.isInstalled)
    #expect(found.dataDirectory == "/Users/me/.gemini")
}

@Test func dataFolderEnvironmentOverrideIsHonoured() {
    var mac = FakeMac()
    mac.environment = ["CODEX_HOME": "/Volumes/work/codex"]
    mac.directories = ["/Volumes/work/codex", "/Users/me/.codex"]
    let found = AgentDetector(environment: mac, searchPath: []).detect(definition("codex"))
    #expect(found.dataDirectory == "/Volumes/work/codex")
}

@Test func agentWithSeveralAppsListsEachOnce() {
    var mac = FakeMac()
    let app = AppInstall(path: "/Applications/Antigravity.app", bundleIdentifier: "com.google.antigravity",
                         name: "Antigravity", version: "2.19.1")
    let ide = AppInstall(path: "/Applications/Antigravity IDE.app", bundleIdentifier: "com.google.antigravity-ide",
                         name: "Antigravity IDE", version: "2.9.0")
    mac.apps = ["com.google.antigravity": [app], "com.google.antigravity-ide": [ide, app]]
    let found = AgentDetector(environment: mac, searchPath: []).detect(definition("antigravity"))
    #expect(found.apps == [app, ide])
}

@Test func nothingInstalledMeansNothingFound() {
    let found = AgentDetector(environment: FakeMac(), searchPath: ["/usr/bin"]).detectAll()
    #expect(found.count == AgentDefinition.catalog.count)
    #expect(found.allSatisfy { !$0.isInstalled && $0.dataDirectory == nil })
}

// MARK: - Search path

@Test func searchPathPutsTheLoginShellFirstAndRemovesDuplicates() {
    let path = ExecutableSearchPath.build(
        loginShellPath: "/Users/me/.local/bin:/opt/homebrew/bin:/usr/bin",
        processPath: "/usr/bin:/bin",
        home: "/Users/me",
        nvmNodeVersions: []
    )
    #expect(Array(path.prefix(3)) == ["/Users/me/.local/bin", "/opt/homebrew/bin", "/usr/bin"])
    #expect(Set(path).count == path.count)
    #expect(path.contains("/Users/me/.bun/bin"))
}

@Test func searchPathAddsNvmVersionsNewestFirst() {
    let path = ExecutableSearchPath.build(loginShellPath: nil, processPath: nil, home: "/Users/me",
                                          nvmNodeVersions: ["v9.11.2", "v22.18.0", "v20.1.0"])
    let nvm = path.filter { $0.contains("/.nvm/") }
    #expect(nvm == ["/Users/me/.nvm/versions/node/v22.18.0/bin",
                    "/Users/me/.nvm/versions/node/v20.1.0/bin",
                    "/Users/me/.nvm/versions/node/v9.11.2/bin"])
}

@Test func searchPathDropsRelativeEntries() {
    let path = ExecutableSearchPath.build(loginShellPath: "node_modules/.bin:.:/usr/bin", processPath: nil,
                                          home: "/Users/me", nvmNodeVersions: [])
    #expect(path.allSatisfy { $0.hasPrefix("/") })
}

@Test func homeIsAbbreviatedForDisplayOnlyAtAFolderBoundary() {
    #expect(ExecutableSearchPath.abbreviatingHome("/Users/me/.claude", home: "/Users/me") == "~/.claude")
    #expect(ExecutableSearchPath.abbreviatingHome("/Users/meg/.claude", home: "/Users/me") == "/Users/meg/.claude")
}
