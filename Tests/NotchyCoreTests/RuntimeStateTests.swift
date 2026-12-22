import Foundation
import Testing
@testable import NotchyCore

private let now = Date(timeIntervalSince1970: 1_000)

private func request(_ id: String, session: String = "s1", at time: Date = now) -> ApprovalRequest {
    ApprovalRequest(sessionKey: session, providerRequestID: id, provider: .codex, kind: .command,
                    title: "Run swift test", detail: "swift test", reason: nil,
                    allowsSessionApproval: true, createdAt: time)
}

// MARK: - State machine

@Test func approvalPutsTheTurnInWaitingAndResolvingReturnsToWork() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.approvalRequested(request("1")))
    #expect(turn.phase == .waitingForApproval)
    #expect(turn.phase.isActive)
    turn.apply(.approvalRequested(request("2")))
    turn.apply(.approvalResolved(id: request("1").id, approved: true))
    #expect(turn.phase == .waitingForApproval) // Still one left.
    turn.apply(.approvalResolved(id: request("2").id, approved: false))
    #expect(turn.phase == .thinking)
    #expect(turn.pendingApprovals.isEmpty)
}

@Test func questionPutsTheTurnInWaitingUntilItIsAnswered() {
    let question = UserQuestion(sessionKey: "s1", providerRequestID: "9", provider: .claudeCode,
                                question: "Which database?", options: ["SQLite", "Postgres"], createdAt: now)
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.questionAsked(question))
    turn.apply(.questionAsked(question)) // A duplicate changes nothing.
    #expect(turn.phase == .waitingForApproval)
    #expect(turn.pendingQuestions == [question])
    #expect(NotchActivity.from(turn).label == "Has a question")
    #expect(NotchActivity.from(turn).detail == "Which database?")
    // An approval open at the same time keeps the turn waiting after the answer.
    turn.apply(.approvalRequested(request("1")))
    turn.apply(.questionResolved(id: question.id))
    #expect(turn.phase == .waitingForApproval)
    turn.apply(.approvalResolved(id: request("1").id, approved: true))
    #expect(turn.phase == .thinking)

    turn.apply(.questionAsked(question))
    turn.apply(.cancelled)
    #expect(turn.pendingQuestions.isEmpty)
}

@Test func questionFromAnAgentIsCutToFitTheCard() {
    let question = UserQuestion(sessionKey: "s", providerRequestID: "1", provider: .claudeCode,
                                question: "  " + String(repeating: "a", count: 5_000),
                                options: ["Yes", " Yes ", "", "No"] + (1...10).map { "Option \($0)" }, createdAt: now)
    #expect(question.question.count == UserQuestion.maximumQuestionLength)
    #expect(question.options.prefix(3) == ["Yes", "No", "Option 1"])
    #expect(question.options.count == UserQuestion.maximumOptions)
    #expect(question.id == "s#1")
}

@Test func resolvingAfterTextHasArrivedReturnsToStreaming() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.textDelta("Working on it"))
    turn.apply(.approvalRequested(request("1")))
    turn.apply(.textDelta(" still")) // Text while waiting doesn't leave the wait.
    #expect(turn.phase == .waitingForApproval)
    turn.apply(.approvalResolved(id: request("1").id, approved: true))
    #expect(turn.phase == .streaming)
}

@Test func duplicateApprovalRequestIsIgnored() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.approvalRequested(request("1")))
    turn.apply(.approvalRequested(request("1")))
    #expect(turn.pendingApprovals.count == 1)
}

@Test func usageLimitIsItsOwnTerminalState() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.stepStarted(id: "a", title: "Reading x", kind: .read))
    turn.apply(.usageLimitReached(message: "You've hit your usage limit."))
    #expect(turn.phase == .usageLimited("You've hit your usage limit."))
    #expect(!turn.phase.isActive)
    #expect(turn.steps.allSatisfy { $0.state != .running })
}

@Test func terminalStatesIgnoreLateEventsAndDropPendingApprovals() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.approvalRequested(request("1")))
    turn.apply(.cancelled)
    #expect(turn.phase == .stopped)
    #expect(turn.pendingApprovals.isEmpty)
    turn.apply(.textDelta("late"))
    turn.apply(.approvalRequested(request("2")))
    turn.apply(.finished(result: "late"))
    #expect(turn.phase == .stopped)
    #expect(turn.text.isEmpty)
    #expect(turn.pendingApprovals.isEmpty)
}

@Test func waitingForApprovalShowsInTheActivityIndicator() {
    var turn = AgentTurn(id: "t", prompt: "p")
    turn.apply(.approvalRequested(request("1")))
    turn.apply(.approvalRequested(request("2")))
    let activity = NotchActivity.from(turn)
    #expect(activity == NotchActivity(kind: .waiting, detail: "Run swift test", meta: "+1 more", label: "Needs approval"))
    var limited = AgentTurn(id: "u", prompt: "p")
    limited.apply(.usageLimitReached(message: "Limit reached, resets 8:21 AM"))
    #expect(NotchActivity.from(limited).label == "Usage limit")
}

// MARK: - Approval queue

@Test func queueIgnoresDuplicatesAndDeliversADecisionOnce() {
    var queue = ApprovalQueue()
    let first = queue.add(request("1")), duplicate = queue.add(request("1"))
    #expect(first && !duplicate)
    let resolved = queue.resolve(request("1").id), again = queue.resolve(request("1").id)
    #expect(resolved != nil && again == nil)
}

@Test func unansweredRequestsExpire() {
    var queue = ApprovalQueue(timeout: 300)
    queue.add(request("old", at: now))
    queue.add(request("new", at: now.addingTimeInterval(200)))
    #expect(queue.nextExpiry == now.addingTimeInterval(300))
    let expired = queue.expire(now: now.addingTimeInterval(301))
    _ = expired
    #expect(expired.map(\.providerRequestID) == ["old"])
    #expect(queue.pending.map(\.providerRequestID) == ["new"])
}

@Test func endingASessionDropsOnlyItsRequests() {
    var queue = ApprovalQueue()
    queue.add(request("1", session: "a"))
    queue.add(request("2", session: "b"))
    let dropped = queue.drop(sessionKey: "a")
    #expect(dropped.map(\.sessionKey) == ["a"])
    #expect(queue.pending(for: "b").count == 1)
    #expect(queue.pending(for: "a").isEmpty)
}

@Test func sameProviderIDInTwoSessionsIsTwoRequests() {
    var queue = ApprovalQueue()
    let a = queue.add(request("7", session: "a")), b = queue.add(request("7", session: "b"))
    #expect(a && b)
    #expect(queue.pending.count == 2)
}

// MARK: - Capabilities and failures

private let claudeHelp = """
  --effort <level>                      Effort level for the current session
  --include-partial-messages            Include partial message chunks as they
  --mcp-config <configs...>             Load MCP servers from JSON files or
  --model <model>                       Model for the current session. Use an
  --permission-prompts <target>         Who answers permission prompts with
                                        --print: "host" (the SDK host or
                                        --permission-prompt-tool) or "none"
  -r, --resume [value]                  Resume a conversation by session ID
"""

private let codexHelp = """
Commands:
  exec              Run Codex non-interactively [aliases: e]
  app-server        [experimental] Run the app server or related tooling
  resume            Resume a previous interactive session
"""

@Test func capabilitiesComeFromTheInstalledCLIsHelp() {
    let claude = ProviderCapabilities.detect(.claudeCode, help: claudeHelp)
    #expect(claude.approvals && claude.resume && claude.effortSelection && claude.modelSelection && claude.streamingText)
    #expect(!claude.pause)

    let codex = ProviderCapabilities.detect(.codex, help: codexHelp, subcommandHelp: "  -m, --model <MODEL>\n  -c, --config <key=value>")
    #expect(codex.appServer && codex.approvals && codex.resume && codex.modelSelection && codex.effortSelection)

    let oldCodex = ProviderCapabilities.detect(.codex, help: "Commands:\n  exec   Run Codex\n")
    #expect(!oldCodex.appServer && !oldCodex.approvals)
    let oldClaude = ProviderCapabilities.detect(.claudeCode, help: "  --model <model>\n")
    #expect(!oldClaude.approvals)
}

@Test func failuresAreClassified() {
    #expect(AgentFailure.classify("boom", codexErrorInfo: "usageLimitExceeded") == .usageLimit("boom"))
    #expect(AgentFailure.classify("You've hit your usage limit. Upgrade to Pro") == .usageLimit("You've hit your usage limit. Upgrade to Pro"))
    #expect(AgentFailure.classify("Claude AI usage limit reached|1765612800") == .usageLimit("Claude AI usage limit reached|1765612800"))
    #expect(AgentFailure.classify("Invalid API key · Please run /login") == .unauthorized("Invalid API key · Please run /login"))
    #expect(AgentFailure.classify("Something else") == .other("Something else"))
}

// MARK: - Claude approval descriptions

@Test func claudePermissionRequestsAreDescribedForTheCard() {
    func describe(_ tool: String, _ input: String) -> ApprovalRequest {
        ClaudeApprovals.describe(toolName: tool, inputJSON: input, sessionKey: "s", requestID: "3", now: now)
    }
    let bash = describe("Bash", #"{"command":"swift test","description":"Run the tests"}"#)
    #expect(bash.kind == .command && bash.title == "Run “swift test”" && bash.detail == "swift test" && bash.reason == "Run the tests")
    let edit = describe("Edit", #"{"file_path":"/p/Login.swift","old_string":"a\nb","new_string":"a\nb\nc"}"#)
    #expect(edit.kind == .fileChange && edit.title == "Edit Login.swift" && edit.detail == "/p/Login.swift\n−2 +3 lines")
    let write = describe("Write", #"{"file_path":"/p/new.txt","content":"one\ntwo"}"#)
    #expect(write.title == "Write new.txt" && write.detail == "/p/new.txt\n2 lines")
    #expect(describe("Write", #"{"file_path":"/p/one.txt","content":"hi"}"#).detail == "/p/one.txt\n1 line")
    #expect(describe("WebFetch", #"{"url":"https://example.com/a"}"#).title == "Fetch example.com")
    #expect(describe("mcp__github__create_issue", #"{"title":"x"}"#).title == "Use github · create_issue")
    #expect(describe("Bash", "not json").title == "Run …")
    #expect(bash.id == "s#3" && bash.provider == .claudeCode && !bash.allowsSessionApproval)
}
