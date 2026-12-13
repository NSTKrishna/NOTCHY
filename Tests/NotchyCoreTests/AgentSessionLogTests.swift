import Foundation
import Testing
@testable import NotchyCore

private func lines(_ objects: [String]) -> Data { Data((objects.joined(separator: "\n") + "\n").utf8) }
private let date = Date(timeIntervalSince1970: 1_000_000)

// Shapes copied from real logs, trimmed.
private let claudeLog = lines([
    #"{"type":"permission-mode","sessionId":"s1"}"#,
    #"{"type":"user","isMeta":true,"message":{"role":"user","content":"<local-command-caveat>…</local-command-caveat>"},"cwd":"/repo","sessionId":"s1"}"#,
    #"{"type":"user","message":{"role":"user","content":[{"type":"text","text":"Fix the login bug\nplease"}]},"cwd":"/repo","sessionId":"s1","timestamp":"2026-12-13T05:00:00Z"}"#,
    #"{"type":"assistant","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"Looking."},{"type":"tool_use","id":"t","name":"Read","input":{}}]},"sessionId":"s1"}"#,
    #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"t","content":"…"}]},"sessionId":"s1"}"#,
    #"{"type":"assistant","isSidechain":true,"message":{"content":[{"type":"text","text":"subagent noise"}]},"sessionId":"s1"}"#,
    #"{"type":"assistant","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"Fixed it."}]},"sessionId":"s1"}"#,
    #"{"type":"ai-title","aiTitle":"Fix login bug","sessionId":"s1"}"#,
    #"{"type":"user","message":{"role":"user","content":"Thanks"},"cwd":"/repo","sessionId":"s1"}"#,
])

private let codexLog = lines([
    #"{"type":"session_meta","payload":{"id":"01a26cc4-5e95-7990-8115-098f44b71ada","cwd":"/proj","timestamp":"2026-12-13"}}"#,
    #"{"type":"response_item","payload":{"type":"message","role":"developer","content":[{"type":"input_text","text":"instructions"}]}}"#,
    #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"<environment_context>…</environment_context>"}]}}"#,
    #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"Add tests\n\nAttached files:\n- /proj/a.swift"}]}}"#,
    #"{"type":"response_item","payload":{"type":"message","role":"assistant","content":[{"type":"output_text","text":"Added 3 tests."}]}}"#,
])

@Test func claudeSummaryPrefersTheAITitleAndKnowsTheFolder() {
    let summary = AgentSessionLog.summary(agentID: "claude-code", head: claudeLog, path: "/x/s1.jsonl", modified: date)
    #expect(summary == AgentSessionSummary(id: "s1", agentID: "claude-code", title: "Fix login bug",
                                           workingDirectory: "/repo", updated: date, path: "/x/s1.jsonl"))
}

@Test func claudeSummaryFallsBackToTheFirstRealPrompt() {
    let head = lines([
        #"{"type":"user","isMeta":true,"message":{"content":"<caveat>"},"cwd":"/r","sessionId":"s2"}"#,
        #"{"type":"user","message":{"content":"Explain the build\nin detail"},"cwd":"/r","sessionId":"s2"}"#,
    ])
    #expect(AgentSessionLog.summary(agentID: "claude-code", head: head, path: "/x/s2.jsonl", modified: date)?.title
        == "Explain the build")
}

@Test func sessionWithoutAnyPromptIsLeftOut() {
    let head = lines([#"{"type":"permission-mode","sessionId":"s3"}"#])
    #expect(AgentSessionLog.summary(agentID: "claude-code", head: head, path: "/x/s3.jsonl", modified: date) == nil)
}

@Test func truncatedLastLineIsIgnored() {
    let cut = claudeLog.prefix(claudeLog.count - 20)
    #expect(AgentSessionLog.summary(agentID: "claude-code", head: Data(cut), path: "/x/s1.jsonl", modified: date) != nil)
}

@Test func claudeTranscriptSkipsToolResultsMetaAndSidechains() {
    let turns = AgentSessionLog.transcript(agentID: "claude-code", data: claudeLog)
    #expect(turns.map(\.prompt) == ["Fix the login bug\nplease", "Thanks"])
    #expect(turns[0].text == "Looking.\n\nFixed it.")
    #expect(turns[0].model == "claude-opus-5-5")
    #expect(turns[0].phase == .done)
}

@Test func codexSummaryAndTranscriptSkipInjectedContext() {
    let path = "/s/rollout-2026-12-13T05-48-58-01a26cc4-5e95-7990-8115-098f44b71ada.jsonl"
    let summary = AgentSessionLog.summary(agentID: "codex", head: codexLog, path: path, modified: date)
    #expect(summary?.id == "01a26cc4-5e95-7990-8115-098f44b71ada")
    #expect(summary?.title == "Add tests")
    #expect(summary?.workingDirectory == "/proj")
    let turns = AgentSessionLog.transcript(agentID: "codex", data: codexLog)
    #expect(turns.map(\.prompt) == ["Add tests"])
    #expect(turns.first?.text == "Added 3 tests.")
}

@Test func foldersAreGroupedAndSortedByLastUse() {
    func session(_ id: String, _ cwd: String?, _ t: Double) -> AgentSessionSummary {
        AgentSessionSummary(id: id, agentID: "codex", title: id, workingDirectory: cwd,
                            updated: Date(timeIntervalSince1970: t), path: id)
    }
    let folders = AgentFolderSummary.group([session("a", "/one", 1), session("b", "/two", 5),
                                            session("c", "/one", 9), session("d", nil, 20)])
    #expect(folders.map(\.path) == ["/one", "/two"])
    #expect(folders.first?.sessionCount == 2)
    #expect(folders.first?.name == "one")
}

@Test func sessionFilesAreFoundWhereEachAgentKeepsThem() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let claude = root.appendingPathComponent("claude"), codex = root.appendingPathComponent("codex")
    for (dir, file) in [(claude.appendingPathComponent("projects/-repo"), "s1.jsonl"),
                        (claude.appendingPathComponent("projects/-repo/subagents"), "agent.jsonl"),
                        (codex.appendingPathComponent("sessions/2026/12/13"), "rollout-x-id.jsonl"),
                        (codex.appendingPathComponent("sessions/2026/12/13"), "other.jsonl")] {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: dir.appendingPathComponent(file))
    }
    #expect(AgentSessionLog.sessionFiles(agentID: "claude-code", dataDirectory: claude.path).map { ($0.path as NSString).lastPathComponent } == ["s1.jsonl"])
    #expect(AgentSessionLog.sessionFiles(agentID: "codex", dataDirectory: codex.path).map { ($0.path as NSString).lastPathComponent } == ["rollout-x-id.jsonl"])
    #expect(AgentSessionLog.lastActivity(agentID: "gemini-cli", dataDirectory: root.path) == nil)
}

@Test func editorContextTagsBeforeThePromptAreDropped() {
    #expect(AgentSessionLog.strippingLeadingTags("<ide_opened_file>The user opened a.swift</ide_opened_file>Fix this") == "Fix this")
    #expect(AgentSessionLog.strippingLeadingTags("<a>x</a> <b/>\nHello") == "Hello")
    #expect(AgentSessionLog.strippingLeadingTags("<command-name>/clear</command-name>") == "")
    #expect(AgentSessionLog.strippingLeadingTags("<unclosed> text") == "<unclosed> text")
    let head = lines([#"{"type":"user","message":{"content":"<ide_selection>code</ide_selection>Why does this crash?"},"cwd":"/r","sessionId":"s9"}"#])
    #expect(AgentSessionLog.summary(agentID: "claude-code", head: head, path: "/x/s9.jsonl", modified: date)?.title == "Why does this crash?")
}

@Test func customTitleWinsOverTheGeneratedOne() {
    let head = lines([
        #"{"type":"user","message":{"content":"hello"},"cwd":"/r","sessionId":"s8"}"#,
        #"{"type":"ai-title","aiTitle":"Greeting","sessionId":"s8"}"#,
        #"{"type":"custom-title","customTitle":"My session","sessionId":"s8"}"#,
    ])
    #expect(AgentSessionLog.summary(agentID: "claude-code", head: head, path: "/x/s8.jsonl", modified: date)?.title == "My session")
}
