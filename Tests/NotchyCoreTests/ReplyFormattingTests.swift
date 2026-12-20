import Foundation
import Testing
@testable import NotchyCore

@Suite struct ReplyFormattingTests {
    // MARK: Tables and fences

    @Test func tables() {
        #expect(MarkdownBlock.parse("Moods:\n\n| Pet | When |\n| :--- | ---: |\n| **Hops** | `a|b` |\n| one |\n\nDone") == [
            .paragraph("Moods:"),
            .table(.init(alignments: [.leading, .trailing], header: ["Pet", "When"], rows: [["**Hops**", "`a|b`"], ["one", ""]])),
            .paragraph("Done"),
        ])
    }

    @Test func emptyHeaderCellKeepsItsColumn() {
        #expect(MarkdownBlock.parse("| | Claude | Codex |\n| --- | --- | --- |\n| Idle | a | b |") == [
            .table(.init(alignments: [.leading, .leading, .leading], header: ["", "Claude", "Codex"], rows: [["Idle", "a", "b"]])),
        ])
    }

    @Test func pipesAloneAreNotATable() {
        #expect(MarkdownBlock.parse("run a | b\nthen c") == [.paragraph("run a | b\nthen c")])
        // Still arriving: the line under the header isn't there yet.
        #expect(MarkdownBlock.parse("| a | b |") == [.paragraph("| a | b |")])
    }

    @Test func longerFencesHoldShorterOnes() {
        #expect(MarkdownBlock.parse("````md\n```swift\nlet a\n```\n````") == [
            .code(language: "md", code: "```swift\nlet a\n```", isClosed: true),
        ])
    }

    @Test func codeUnderAListItemLosesItsInset() {
        #expect(MarkdownBlock.parse("1. Run:\n   ```sh\n   if x\n     y\n   ```") == [
            .listItem(marker: "1.", text: "Run:", indent: 0),
            .code(language: "sh", code: "if x\n  y", isClosed: true),
        ])
    }

    // MARK: Highlighting

    private func kinds(_ code: String, _ language: String) -> [String: CodeHighlighter.Kind] {
        Dictionary(CodeHighlighter.tokens(code, language: language).map { ($0.text, $0.kind) }) { first, _ in first }
    }

    @Test func coloursSwift() {
        let kinds = kinds("let name = load(\"a // b\", 42) as String // why", "swift")
        #expect(kinds["let"] == .keyword)
        #expect(kinds["load"] == .call)
        #expect(kinds["\"a // b\""] == .string)
        #expect(kinds["42"] == .number)
        #expect(kinds["String"] == .type)
        #expect(kinds["// why"] == .comment)
        #expect(self.kinds("trim(in: x)", "swift")["in"] == nil)
        #expect(self.kinds("default: x", "swift")["default"] == .keyword)
    }

    @Test func coloursJSONAndShell() {
        #expect(kinds("{\"key\": \"value\", \"on\": true}", "json")["\"key\""] == .property)
        #expect(kinds("{\"key\": \"value\"}", "json")["\"value\""] == .string)
        #expect(kinds("curl http://x/#a $HOME # note", "bash")["# note"] == .comment)
        #expect(kinds("echo $HOME", "bash")["$HOME"] == .property)
    }

    @Test(arguments: ["swift", "ts", "python", "bash", "json", "sql", "html", "css", "yaml", "nonsense"])
    func neverLosesAnything(language: String) {
        for code in ["", "it's a \"half", "/* open", "\"\"\"\nopen", "'", "a\\", "`x", "é🎉 = \"🎉\\\"", "x = '\\", "#", "$", "@", "1.", "func a() {\n\t'x'\n}\n"] {
            #expect(CodeHighlighter.tokens(code, language: language).map(\.text).joined() == code)
        }
    }

    // MARK: Changes

    @Test func editShowsWhatChanged() {
        let edit = FileEdit(path: "/a/Login.swift", old: "a\nb\nc\nd\ne", new: "a\nb\nX\nY\nd\ne")
        #expect((edit.added, edit.removed) == (2, 1))
        #expect(edit.lines.map(\.kind) == [.same, .same, .removed, .added, .added, .same, .same])
        #expect(edit.name == "Login.swift")
    }

    @Test func newFileIsAllAddedAndCut() {
        let edit = FileEdit(path: "/a/b", old: "", new: (1...500).map(String.init).joined(separator: "\n") + "\n")
        #expect((edit.added, edit.removed) == (500, 0))
        #expect(edit.lines.count == FileEdit.lineLimit && edit.isCut)
    }

    @Test func readsDiffsAndPatches() {
        let diff = FileEdit(path: "x", diff: "--- a/x\n+++ b/x\n@@ -1 +1 @@\n-old\n+new\n same\n@@ -9 +9 @@\n+more")
        #expect((diff.added, diff.removed) == (2, 1))
        #expect(diff.lines.map(\.kind) == [.removed, .added, .same, .gap, .added])
        let patch = FileEdit.patch("*** Begin Patch\n*** Update File: a.swift\n@@\n-x\n+y\n*** Add File: b.swift\n+z\n*** End Patch")
        #expect(patch.map(\.path) == ["a.swift", "b.swift"])
        #expect(patch.map(\.added) == [1, 1])
    }

    @Test func editsToOneFileAreCountedTogether() {
        let merged = FileEdit.merged([FileEdit(path: "a", old: "1", new: "2"), FileEdit(path: "b", old: "", new: "x"),
                                      FileEdit(path: "a", old: "", new: "3\n4")])
        #expect(merged.map(\.path) == ["a", "b"])
        #expect((merged[0].added, merged[0].removed) == (3, 1))
    }

    // MARK: Order

    private func worked() -> AgentTurn {
        var turn = AgentTurn(id: "t", prompt: "p")
        for event: AgentChatEvent in [
            .textBlockStarted, .textDelta("I'll look."), .stepStarted(id: "1", title: "Reading a", kind: .read), .stepFinished(id: "1", failed: false),
            .stepStarted(id: "2", title: "Editing a", kind: .edit, detail: .edits([FileEdit(path: "a", old: "1", new: "2")])),
            .stepFinished(id: "2", failed: false),
            .textBlockStarted, .textDelta("Now the tests."), .stepStarted(id: "3", title: "Running “test”", kind: .command),
            .stepFinished(id: "3", failed: false), .textBlockStarted, .textDelta("All done é."),
        ] { turn.apply(event) }
        return turn
    }

    @Test func segmentsFollowTheOrderThingsHappened() {
        let turn = worked()
        #expect(turn.segments == [.text("I'll look."), .steps(Array(turn.steps[0...1])), .text("Now the tests."),
                                  .steps([turn.steps[2]]), .text("All done é.")])
    }

    @Test func finishedTurnFoldsItsWork() {
        var turn = worked()
        turn.apply(.finished(result: nil))
        #expect(turn.parts == [.work(Array(turn.segments.dropLast())), .text("All done é.")])
        #expect(turn.answer == "All done é.")
        #expect(turn.changes.map(\.path) == ["a"])
    }

    @Test func substantialTextIsNeverFolded() {
        var turn = AgentTurn(id: "t", prompt: "p")
        let report = "## Report\n" + String(repeating: "long ", count: 100)
        for event: AgentChatEvent in [.textDelta(report), .stepStarted(id: "1", title: "Updating notes"), .textBlockStarted,
                                      .textDelta("Saved."), .finished(result: nil)] { turn.apply(event) }
        #expect(turn.parts.count == 3)
        #expect(turn.parts.first == .text(report.trimmingCharacters(in: .whitespaces)))
    }

    @Test func pastTitles() {
        #expect(AgentStep(id: "", title: "Reading a.swift").pastTitle == "Read a.swift")
        #expect(AgentStep(id: "", title: "Run the tests").pastTitle == "Run the tests")
    }

    // MARK: Saved sessions

    @Test func wordsAfterAnEditorsNoteAreThePrompt() {
        let log = #"{"type":"user","message":{"content":[{"type":"text","text":"<ide_opened_file>The user opened a.png</ide_opened_file>"},{"type":"text","text":"Fix the layout"}]}}"#
        #expect(AgentSessionLog.transcript(agentID: "claude-code", data: Data(log.utf8)).map(\.prompt) == ["Fix the layout"])
    }

    @Test func liveSessionKeepsItsWordsAndStepsInOrder() throws {
        let log = """
            {"type":"user","uuid":"u","message":{"content":"Fix it"}}
            {"type":"assistant","message":{"content":[{"type":"text","text":"Looking."}]}}
            {"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Read","input":{"file_path":"/p/a.swift"}}]}}
            {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}}
            {"type":"assistant","message":{"content":[{"type":"text","text":"Now the fix."}]}}
            """
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: Data(log.utf8), path: "/x.jsonl", modified: .now))
        #expect(session.turn.segments == [.text("Looking."), .steps(session.turn.steps), .text("Now the fix.")])
        #expect(session.turn.phase.isActive)
    }

    @Test func savedSessionKeepsItsStepsInOrder() throws {
        let log = """
            {"type":"user","message":{"content":"Fix it"}}
            {"type":"assistant","message":{"model":"claude-opus-5-5","content":[{"type":"text","text":"Looking."}]}}
            {"type":"assistant","message":{"content":[{"type":"tool_use","id":"t1","name":"Edit","input":{"file_path":"/p/a.swift","old_string":"1","new_string":"2\\n3"}}]}}
            {"type":"user","message":{"content":[{"type":"tool_result","tool_use_id":"t1"}]}}
            {"type":"user","isCompactSummary":true,"message":{"content":"This session is being continued"}}
            {"type":"assistant","message":{"content":[{"type":"text","text":"Fixed."}]}}
            """
        let turns = AgentSessionLog.transcript(agentID: "claude-code", data: Data(log.utf8))
        let turn = try #require(turns.first)
        #expect(turns.count == 1)
        #expect(turn.phase == .done && turn.model == "claude-opus-5-5")
        #expect(turn.text == "Looking.\n\nFixed.")
        #expect(turn.steps.map(\.title) == ["Editing a.swift"])
        #expect((turn.changes.first?.added, turn.changes.first?.removed) == (2, 1))
        #expect(turn.answer == "Fixed.")
    }
}
