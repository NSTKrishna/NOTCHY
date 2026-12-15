import Foundation
import Testing
@testable import NotchyCore

private func turn(_ events: [AgentChatEvent], prompt: String = "Fix the sign-up bug") -> AgentTurn {
    var turn = AgentTurn(id: "t", prompt: prompt)
    events.forEach { turn.apply($0) }
    return turn
}

@Test func beforeAnythingHappensItIsThinkingAboutThePrompt() {
    let activity = NotchActivity.from(turn([]))
    #expect(activity.kind == .thinking)
    #expect(activity.label == "Thinking")
    #expect(activity.detail == "Working on “Fix the sign-up bug”")
}

@Test func readingShowsTheFileAndHowManyHaveBeenRead() {
    let activity = NotchActivity.from(turn([
        .stepStarted(id: "a", title: "Reading Package.swift", kind: .read),
        .stepFinished(id: "a", failed: false),
        .stepStarted(id: "b", title: "Reading NotchView.swift", kind: .read),
    ]))
    #expect(activity == NotchActivity(kind: .reading, detail: "Read NotchView.swift", meta: "2 files", label: "Reading files"))
}

@Test func editingShowsUpdateAndTheEditCount() {
    let activity = NotchActivity.from(turn([.stepStarted(id: "a", title: "Editing Login.swift", kind: .edit)]))
    #expect(activity == NotchActivity(kind: .writing, detail: "Update Login.swift", meta: nil, label: "Writing code"))
}

@Test func commandsShowAPromptAndTheirRunningTime() {
    let start = Date(timeIntervalSince1970: 100)
    let running = turn([.stepStarted(id: "a", title: "Running “swift build”", kind: .command)])
    #expect(NotchActivity.from(running, stepStarted: start, now: start.addingTimeInterval(12))
        == NotchActivity(kind: .terminal, detail: "> swift build", meta: "12s", label: "Running commands"))
    #expect(NotchActivity.from(running, stepStarted: start, now: start.addingTimeInterval(75)).meta == "1m 15s")
}

@Test func streamingReplyShowsItsLatestWords() {
    let activity = NotchActivity.from(turn([
        .textBlockStarted,
        .textDelta("Three things stand between you and a calm launch, starting with the sign-up form"),
    ]))
    #expect(activity.kind == .responding)
    #expect(activity.label == "Writing reply")
    #expect(activity.detail.hasPrefix("…"))
    #expect(activity.detail.hasSuffix("sign-up form"))
}

@Test func finishedFailedAndStoppedTurns() {
    let done = turn([.textDelta("**Fixed.** The email is trimmed now."), .finished(result: nil)])
    #expect(NotchActivity.from(done) == NotchActivity(kind: .success, detail: "Fixed. The email is trimmed now.", meta: nil, label: "Done"))

    let failed = turn([.failed(message: "You've hit your usage limit.")])
    #expect(NotchActivity.from(failed).kind == .failed)
    #expect(NotchActivity.from(failed).detail == "You've hit your usage limit.")

    var stopped = turn([.stepStarted(id: "a", title: "Reading x", kind: .read)])
    stopped.stop()
    #expect(NotchActivity.from(stopped).label == "Stopped")
}

@Test func toolsAreSortedIntoKinds() {
    #expect(ToolTitles.claudeKind(name: "Read") == .read)
    #expect(ToolTitles.claudeKind(name: "Grep") == .search)
    #expect(ToolTitles.claudeKind(name: "MultiEdit") == .edit)
    #expect(ToolTitles.claudeKind(name: "Bash") == .command)
    #expect(ToolTitles.claudeKind(name: "mcp__x__y") == .other)
    #expect(ToolTitles.codexKind(itemType: "command_execution") == .command)
    #expect(ToolTitles.codexKind(itemType: "file_change") == .edit)
}

@Test func betweenStepsItKeepsTheLastStepInViewWhileThinking() {
    let activity = NotchActivity.from(turn([
        .stepStarted(id: "a", title: "Reading README.md", kind: .read), .stepFinished(id: "a", failed: false),
        .stepStarted(id: "b", title: "Reading main.swift", kind: .read), .stepFinished(id: "b", failed: false),
    ]))
    #expect(activity == NotchActivity(kind: .thinking, detail: "Reading main.swift", meta: "2 steps", label: "Thinking"))
}

@Suite("Compact closed-notch states")
struct CompactStateTests {
    @Test("Each kind of activity has one short word, and the list covers them all")
    func words() {
        #expect(NotchActivity.state(of: .terminal) == "Running")
        #expect(NotchActivity.state(of: .waiting) == "Needs you")
        #expect(NotchActivity.state(of: .success) == "Done")
        #expect(NotchActivity.allStates.count == 11)
        #expect(NotchActivity.allStates.allSatisfy { !$0.isEmpty && !$0.contains(" ") || $0 == "Needs you" })
    }

    @Test("A turn running a command reads as Running")
    func fromTurn() {
        var turn = AgentTurn(id: "t", prompt: "build")
        turn.apply(.stepStarted(id: "s", title: "Running “swift build”", kind: .command))
        #expect(NotchActivity.from(turn).state == "Running")
        turn.apply(.finished(result: "ok"))
        #expect(NotchActivity.from(turn).state == "Done")
    }
}
