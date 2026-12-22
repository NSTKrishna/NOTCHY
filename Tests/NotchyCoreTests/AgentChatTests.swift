import Foundation
import Testing
@testable import NotchyCore

private func events(_ backend: AgentChatBackend, _ lines: [String]) -> [AgentChatEvent] {
    var parser = backend.makeParser()
    return lines.flatMap { parser.parse(line: $0) }
}

private func turn(_ backend: AgentChatBackend, _ lines: [String]) -> AgentTurn {
    var turn = AgentTurn(id: "t", prompt: "p")
    for event in events(backend, lines) { turn.apply(event) }
    return turn
}

// MARK: - Arguments

@Test func claudeArgumentsStreamAndResume() {
    #expect(AgentChatBackend.claudeCode.arguments(sessionID: nil, workingDirectory: "/p")
        == ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages"])
    #expect(AgentChatBackend.claudeCode.arguments(sessionID: "abc", workingDirectory: "/p").suffix(2) == ["--resume", "abc"])
}

@Test func codexArgumentsAreReadOnlyAndReadThePromptFromStdin() {
    let fresh = AgentChatBackend.codex.arguments(sessionID: nil, workingDirectory: "/proj")
    #expect(fresh == ["exec", "--json", "--skip-git-repo-check", "--sandbox", "read-only", "--cd", "/proj", "-"])
    let resumed = AgentChatBackend.codex.arguments(sessionID: "t1", workingDirectory: "/proj")
    #expect(resumed.suffix(3) == ["resume", "t1", "-"])
}

@Test func onlyAgentsWithABackendCanChat() {
    #expect(AgentChatBackend(agentID: "claude-code") == .claudeCode)
    #expect(AgentChatBackend(agentID: "codex") == .codex)
    #expect(AgentChatBackend(agentID: "gemini-cli") == .gemini)
    #expect(AgentChatBackend(agentID: "aider") == nil)
}

// MARK: - Claude Code stream (shape copied from a real `claude -p` run, trimmed)

private let claudeRun = [
    #"{"type":"system","subtype":"hook_started","session_id":"s1"}"#,
    #"{"type":"system","subtype":"init","session_id":"s1","model":"claude-opus-5-5","tools":["Read"]}"#,
    #"{"type":"stream_event","event":{"type":"message_start","message":{}}}"#,
    #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}}"#,
    #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Let me "}}}"#,
    #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"look."}}}"#,
    #"{"type":"assistant","message":{"content":[{"type":"text","text":"Let me look."},{"type":"tool_use","id":"tu1","name":"Read","input":{"file_path":"/repo/Package.swift"}}]},"session_id":"s1"}"#,
    #"{"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"tu1","content":"…"}]}}"#,
    #"{"type":"stream_event","event":{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}}"#,
    #"{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"It targets macOS 26."}}}"#,
    #"{"type":"assistant","message":{"content":[{"type":"text","text":"It targets macOS 26."}]},"session_id":"s1"}"#,
    #"{"type":"rate_limit_event","session_id":"s1"}"#,
    #"{"type":"result","subtype":"success","is_error":false,"result":"It targets macOS 26.","session_id":"s1"}"#,
]

@Test func claudeStreamBecomesSessionTextStepsAndFinish() {
    #expect(events(.claudeCode, claudeRun) == [
        .sessionStarted(id: "s1", model: "claude-opus-5-5"),
        .textBlockStarted, .textDelta("Let me "), .textDelta("look."),
        .stepStarted(id: "tu1", title: "Reading Package.swift", kind: .read),
        .stepFinished(id: "tu1", failed: false),
        .textBlockStarted, .textDelta("It targets macOS 26."),
        .finished(result: "It targets macOS 26."),
    ])
}

@Test func claudeTurnSeparatesTextBlocksAndDoesNotDuplicateTheFinalMessage() {
    let result = turn(.claudeCode, claudeRun)
    #expect(result.text == "Let me look.\n\nIt targets macOS 26.")
    #expect(result.phase == .done)
    #expect(result.model == "claude-opus-5-5")
    #expect(result.steps == [AgentStep(id: "tu1", title: "Reading Package.swift", state: .done, kind: .read)])
}

@Test func claudeWithoutPartialMessagesFallsBackToTheAssistantText() {
    let result = turn(.claudeCode, [
        #"{"type":"assistant","message":{"content":[{"type":"text","text":"pong"}]}}"#,
        #"{"type":"result","subtype":"success","is_error":false,"result":"pong"}"#,
    ])
    #expect(result.text == "pong")
}

@Test func claudeErrorResultFailsTheTurn() {
    let result = turn(.claudeCode, [
        #"{"type":"result","subtype":"error_during_execution","is_error":true,"result":"Credit balance is too low"}"#,
    ])
    #expect(result.phase == .failed("Credit balance is too low"))
}

@Test func claudeToolTitlesAreShortAndHuman() {
    #expect(ToolTitles.claude(name: "Bash", input: ["command": "swift build", "description": "build the package"]) == "Build the package")
    #expect(ToolTitles.claude(name: "Bash", input: ["command": "ls -la"]) == "Running “ls -la”")
    #expect(ToolTitles.claude(name: "Grep", input: ["pattern": "TODO"]) == "Searching for “TODO”")
    #expect(ToolTitles.claude(name: "WebFetch", input: ["url": "https://example.com/a"]) == "Reading example.com")
    #expect(ToolTitles.claude(name: "mcp__github__create_issue", input: [:]) == "Using github · create_issue")
}

// MARK: - Codex stream

@Test func codexStreamBecomesStepsTextAndFinish() {
    let result = turn(.codex, [
        #"{"type":"thread.started","thread_id":"th1"}"#,
        #"{"type":"turn.started"}"#,
        #"{"type":"item.completed","item":{"id":"i0","type":"reasoning","text":"thinking"}}"#,
        #"{"type":"item.started","item":{"id":"i1","type":"command_execution","command":"/bin/zsh -lc 'rg TODO'","status":"in_progress"}}"#,
        #"{"type":"item.completed","item":{"id":"i1","type":"command_execution","command":"/bin/zsh -lc 'rg TODO'","exit_code":0,"status":"completed"}}"#,
        #"{"type":"item.completed","item":{"id":"i2","type":"agent_message","text":"Found 3 TODOs."}}"#,
        #"{"type":"turn.completed","usage":{"input_tokens":10}}"#,
    ])
    #expect(result.steps == [AgentStep(id: "i1", title: "Running “rg TODO”", state: .done, kind: .command)])
    #expect(result.text == "Found 3 TODOs.")
    #expect(result.phase == .done)
}

@Test func codexFailureIsReportedOnceWithItsMessage() {
    // Copied from a real `codex exec --json` run on an account at its usage limit.
    let lines = [
        #"{"type":"thread.started","thread_id":"01a26cc2"}"#,
        #"{"type":"turn.started"}"#,
        #"{"type":"error","message":"You’ve hit your usage limit."}"#,
        #"{"type":"turn.failed","error":{"message":"You’ve hit your usage limit."}}"#,
    ]
    #expect(events(.codex, lines) == [
        .sessionStarted(id: "01a26cc2", model: nil),
        .failed(message: "You’ve hit your usage limit."),
    ])
    #expect(turn(.codex, lines).phase == .failed("You’ve hit your usage limit."))
}

@Test func garbageLinesAreIgnored() {
    #expect(events(.codex, ["Reading additional input from stdin...", "", "{not json", #"{"no":"type"}"#]).isEmpty)
}

// MARK: - Turn

@Test func stoppingEndsRunningStepsAndIgnoresLaterEvents() {
    var t = AgentTurn(id: "t", prompt: "p")
    t.apply(.stepStarted(id: "a", title: "Reading x"))
    #expect(t.currentStep?.id == "a")
    t.stop()
    t.apply(.textDelta("late"))
    #expect(t.phase == .stopped)
    #expect(t.text.isEmpty)
    #expect(t.steps.first?.state == .done)
    #expect(t.currentStep == nil)
}

// MARK: - Models

@Test func modelAndEffortAreAddedBeforeResume() {
    #expect(AgentChatBackend.claudeCode.arguments(sessionID: "s", workingDirectory: "/p", model: "opus", effort: "high")
        == ["-p", "--output-format", "stream-json", "--verbose", "--include-partial-messages",
            "--model", "opus", "--effort", "high", "--resume", "s"])
    #expect(AgentChatBackend.codex.arguments(sessionID: "t", workingDirectory: "/p", model: "gpt-x", effort: "low")
        == ["exec", "--json", "--skip-git-repo-check", "--sandbox", "read-only", "--cd", "/p",
            "--model", "gpt-x", "-c", #"model_reasoning_effort="low""#, "resume", "t", "-"])
}

@Test func codexMenuListsVisibleModelsWithTheirEffortsAndReadsDefaultsFromConfig() {
    let cache = Data(#"""
    {"models":[
      {"slug":"gpt-a","display_name":"GPT-A","visibility":"list","supported_reasoning_levels":[{"effort":"low"},{"effort":"high"}]},
      {"slug":"gpt-hidden","display_name":"Hidden","visibility":"hide","supported_reasoning_levels":[]},
      {"slug":"gpt-b","display_name":"GPT-B","visibility":"list","supported_reasoning_levels":[{"effort":"medium"}]}
    ]}
    """#.utf8)
    let config = """
    # comment
    model = "gpt-b"
    model_reasoning_effort = 'medium' # inline comment

    [projects."/x"]
    model = "ignored"
    """
    let menu = AgentModels.codexMenu(modelsCache: cache, config: config)
    #expect(menu.options.map(\.id) == ["gpt-a", "gpt-b"])
    #expect(menu.defaultModelID == "gpt-b")
    #expect(menu.defaultEffort == "medium")
    #expect(menu.efforts(for: nil) == ["medium"])
    #expect(menu.efforts(for: "gpt-a") == ["low", "high"])
    #expect(menu.name(of: "gpt-a") == "GPT-A")
}

@Test func codexMenuCopesWithMissingFiles() {
    let menu = AgentModels.codexMenu(modelsCache: nil, config: nil)
    #expect(menu.options.isEmpty)
    #expect(menu.defaultModelID == nil)
    #expect(!menu.defaultEfforts.isEmpty)
}

@Test func claudeMenuOffersFamilyAliases() {
    let menu = AgentModels.claudeMenu()
    #expect(menu.options.map(\.id) == ["fable", "opus", "sonnet", "haiku"])
    #expect(AgentModels.effortName("xhigh") == "Extra high")
}
