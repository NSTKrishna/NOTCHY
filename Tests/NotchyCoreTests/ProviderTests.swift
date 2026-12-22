import Foundation
import Testing
@testable import NotchyCore

// MARK: - Codex mapper (unit)

private let now = Date(timeIntervalSince1970: 5_000)

@Test func codexNotificationsBecomeStreamingTextStepsAndFinish() {
    var mapper = CodexAppServerMapper()
    var events: [AgentChatEvent] = []
    events += mapper.events(method: "item/started", params: ["item": ["type": "agentMessage", "id": "m1"]])
    events += mapper.events(method: "item/agentMessage/delta", params: ["itemId": "m1", "delta": "Hel"])
    events += mapper.events(method: "item/agentMessage/delta", params: ["itemId": "m1", "delta": "lo"])
    events += mapper.events(method: "item/started", params: ["item": ["type": "commandExecution", "id": "c1",
                                                                       "command": "/bin/zsh -lc 'swift test'"]])
    events += mapper.events(method: "item/completed", params: ["item": ["type": "commandExecution", "id": "c1", "exitCode": 1]])
    events += mapper.events(method: "item/completed", params: ["item": ["type": "agentMessage", "id": "m1", "text": "Hello"]])
    events += mapper.events(method: "turn/completed", params: ["turn": ["id": "t1", "status": "completed"]])
    #expect(events == [
        .textBlockStarted, .textDelta("Hel"), .textDelta("lo"),
        .stepStarted(id: "c1", title: "Running “swift test”", kind: .command),
        .stepFinished(id: "c1", failed: true),
        .finished(result: nil),
    ])
}

@Test func codexMessageWithoutDeltasArrivesWhole() {
    var mapper = CodexAppServerMapper()
    let events = mapper.events(method: "item/completed", params: ["item": ["type": "agentMessage", "id": "m2", "text": "Done."]])
    #expect(events == [.textDelta("Done.")])
}

@Test func codexInterruptedTurnIsCancelledAndUsageLimitIsItsOwnState() {
    var mapper = CodexAppServerMapper()
    #expect(mapper.events(method: "turn/completed", params: ["turn": ["id": "t", "status": "interrupted"]]) == [.cancelled])
    _ = mapper.events(method: "error", params: ["error": ["message": "You’ve hit your usage limit.", "codexErrorInfo": "usageLimitExceeded"],
                                                "willRetry": false])
    #expect(mapper.events(method: "turn/completed", params: ["turn": ["id": "t", "status": "failed"]])
        == [.usageLimitReached(message: "You’ve hit your usage limit.")])
    let failed = mapper.events(method: "turn/completed", params: ["turn": ["id": "t", "status": "failed",
                                                                           "error": ["message": "Bad request", "codexErrorInfo": "badRequest"]]])
    #expect(failed == [.failed(message: "Bad request")])
}

@Test func codexApprovalRequestsAreDescribedFromTheirItems() {
    var mapper = CodexAppServerMapper()
    _ = mapper.events(method: "item/started", params: ["item": ["type": "fileChange", "id": "f1",
                                                                "changes": [["path": "/p/Login.swift", "kind": "update"]]]])
    let edit = mapper.approvalRequest(method: "item/fileChange/requestApproval", requestID: "7",
                                      params: ["itemId": "f1", "threadId": "th", "turnId": "tu", "startedAtMs": 1, "reason": "Fix the bug"],
                                      sessionKey: "s", now: now)
    #expect(edit?.title == "Edit Login.swift")
    #expect(edit?.detail == "/p/Login.swift")
    #expect(edit?.reason == "Fix the bug")
    #expect(edit?.id == "s#7")

    let command = mapper.approvalRequest(method: "item/commandExecution/requestApproval", requestID: "8",
                                         params: ["itemId": "c1", "command": "/bin/zsh -lc 'rm -rf build'",
                                                  "availableDecisions": ["accept", "decline", "cancel"]],
                                         sessionKey: "s", now: now)
    #expect(command?.kind == .command)
    #expect(command?.title == "Run “rm -rf build”")
    #expect(command?.allowsSessionApproval == false)
    #expect(mapper.approvalRequest(method: "item/tool/requestUserInput", requestID: "9", params: [:], sessionKey: "s", now: now) == nil)
}

@Test func codexDecisionsAndThreadSettingsNeverWidenTheSandbox() {
    #expect(CodexAppServerMapper.approvalResult(.allow)["decision"] as? String == "accept")
    #expect(CodexAppServerMapper.approvalResult(.allowForSession)["decision"] as? String == "acceptForSession")
    #expect(CodexAppServerMapper.approvalResult(.deny(reason: "no"))["decision"] as? String == "decline")
    let start = CodexAppServerMapper.threadStartParams(cwd: "/p", model: nil)
    #expect(start["sandbox"] as? String == "read-only")
    #expect(start["approvalPolicy"] as? String == "on-request")
    let resume = CodexAppServerMapper.threadResumeParams(threadID: "th", cwd: "/p", model: "gpt-x")
    #expect(resume["threadId"] as? String == "th")
    #expect(resume["sandbox"] as? String == "read-only")
}

@Test func claudeArgumentsAddThePromptToolOnlyWhenApprovalsAreRouted() async {
    let launch = SessionLaunch(sessionKey: "s", executable: "/bin/true", workingDirectory: "/tmp", environment: [:], resumeID: "abc")
    let capabilities = ProviderCapabilities(approvals: true, resume: true, modelSelection: true, effortSelection: true,
                                            streamingText: true, appServer: false)
    let route = ClaudeApprovalRoute(mcpConfig: "{}", toolName: "mcp__notchy__approve", respond: { _, _ in })
    let routed = await MainActor.run {
        ClaudeProviderSession(launch: launch, capabilities: capabilities, approvals: route).arguments(options: TurnOptions(model: "opus"))
    }
    #expect(routed.contains("--permission-prompt-tool"))
    #expect(routed.contains("mcp__notchy__approve"))
    #expect(routed.contains("--resume"))
    #expect(!routed.contains("bypassPermissions") && !routed.contains("--permission-mode"))
    // Questions are off unless the route names the tool for them.
    #expect(!routed.contains("--allowedTools") && !routed.contains("--append-system-prompt"))
    let asking = ClaudeApprovalRoute(mcpConfig: "{}", toolName: "mcp__notchy__approve",
                                     questionToolName: "mcp__notchy__ask_user", respond: { _, _ in })
    let withQuestions = await MainActor.run {
        ClaudeProviderSession(launch: launch, capabilities: capabilities, approvals: asking).arguments(options: TurnOptions())
    }
    #expect(withQuestions.firstIndex(of: "--allowedTools").map { withQuestions[$0 + 1] } == "mcp__notchy__ask_user")
    #expect(withQuestions.firstIndex(of: "--disallowedTools").map { withQuestions[$0 + 1] } == "AskUserQuestion")
    #expect(withQuestions.firstIndex(of: "--append-system-prompt").map { withQuestions[$0 + 1] }?.contains("mcp__notchy__ask_user") == true)
    #expect(ToolTitles.claude(name: "mcp__notchy__ask_user", input: [:]) == "Asking you a question")
    let plain = await MainActor.run {
        ClaudeProviderSession(launch: launch, capabilities: capabilities, approvals: nil).arguments(options: TurnOptions())
    }
    #expect(!plain.contains("--permission-prompt-tool"))
}

// MARK: - Sessions against stand-in agents (integration)

/// Writes an executable script to a temporary file.
private func script(_ name: String, _ body: String) throws -> String {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-test-\(UUID().uuidString.prefix(8))-\(name)")
    try body.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url.path
}

/// A stand-in for `claude -p --input-format stream-json`: answers each prompt with its number and
/// its own process id, until interrupted or told to fail.
private let fakeClaude = #"""
#!/usr/bin/python3
import json, os, sys
def send(o): sys.stdout.write(json.dumps(o) + "\n"); sys.stdout.flush()
assert "--input-format" in sys.argv
count = 0
for line in sys.stdin:
    m = json.loads(line)
    if m["type"] == "control_request":
        send({"type": "control_response", "response": {"subtype": "success", "request_id": m["request_id"]}})
        send({"type": "result", "subtype": "error_during_execution", "is_error": True})
        continue
    count += 1
    text = m["message"]["content"]
    send({"type": "system", "subtype": "init", "session_id": "cs-9", "model": "claude-test"})
    if "slow" in text: continue
    if "fail" in text:
        send({"type": "result", "subtype": "success", "is_error": True, "result": "Not logged in"})
        continue
    reply = "%s %d from %d resumed=%s" % (text, count, os.getpid(), "--resume" in sys.argv)
    send({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": reply}}})
    send({"type": "result", "subtype": "success", "is_error": False, "result": reply})
"""#

/// A stand-in for the narrator's `claude`: answers each prompt with its text in capitals, slowly
/// when asked to, and exits at once when started as "broken".
private let fakeNarrator = #"""
#!/usr/bin/python3
import json, os, sys, time
assert sys.argv[sys.argv.index("--tools") + 1] == "" and "--no-session-persistence" in sys.argv
if os.environ.get("BROKEN"): sys.exit(2)
for line in sys.stdin:
    text = json.loads(line)["message"]["content"]
    if "slow" in text: time.sleep(0.6)
    print(json.dumps({"type": "result", "subtype": "success", "is_error": "fail" in text, "result": text.upper()}), flush=True)
"""#

/// A stand-in for `codex app-server`: the handshake, a turn with streamed text and a command
/// that needs approval, and interruption.
private let fakeCodex = #"""
#!/usr/bin/python3
import json, sys
def send(o): sys.stdout.write(json.dumps(o) + "\n"); sys.stdout.flush()
turn = None
for line in sys.stdin:
    m = json.loads(line); method = m.get("method"); i = m.get("id")
    if method == "initialize": send({"id": i, "result": {"userAgent": "fake"}})
    elif method in ("thread/start", "thread/resume"):
        send({"id": i, "result": {"thread": {"id": m["params"].get("threadId", "th-1")}, "model": "gpt-fake",
                                  "sandbox": m["params"]["sandbox"], "approvalPolicy": m["params"]["approvalPolicy"]}})
    elif method == "turn/start":
        text = m["params"]["input"][0]["text"]; turn = "tu-1"
        send({"id": i, "result": {"turn": {"id": turn}}})
        send({"method": "turn/started", "params": {"turn": {"id": turn}}})
        if "slow" in text: continue
        send({"method": "item/started", "params": {"item": {"type": "agentMessage", "id": "m1"}}})
        send({"method": "item/agentMessage/delta", "params": {"itemId": "m1", "delta": "Creating it."}})
        send({"method": "item/started", "params": {"item": {"type": "commandExecution", "id": "c1", "command": "/bin/zsh -lc 'touch hello.txt'"}}})
        send({"id": 99, "method": "item/commandExecution/requestApproval",
              "params": {"itemId": "c1", "command": "/bin/zsh -lc 'touch hello.txt'", "threadId": "th-1", "turnId": turn,
                         "startedAtMs": 1, "availableDecisions": ["accept", "acceptForSession", "decline", "cancel"]}})
    elif i == 99 and method is None:
        decision = m["result"]["decision"]
        send({"method": "item/completed", "params": {"item": {"type": "commandExecution", "id": "c1",
              "exitCode": 0 if decision == "accept" else None, "status": "completed" if decision == "accept" else "declined"}}})
        send({"method": "turn/completed", "params": {"turn": {"id": turn, "status": "completed"}}})
    elif method == "turn/interrupt":
        send({"id": i, "result": {}})
        send({"method": "turn/completed", "params": {"turn": {"id": turn, "status": "interrupted"}}})
"""#

@MainActor
private final class EventLog {
    var events: [AgentChatEvent] = []

    func waitFor(_ predicate: ([AgentChatEvent]) -> Bool, seconds: Double = 10) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if predicate(events) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return predicate(events)
    }
}

private func codexCapabilities(appServer: Bool = true) -> ProviderCapabilities {
    ProviderCapabilities(approvals: appServer, resume: true, modelSelection: true, effortSelection: true,
                         streamingText: appServer, appServer: appServer)
}

@Suite(.serialized)
@MainActor
struct ProviderSessionTests {
    @Test func codexAppServerTurnAsksForApprovalAndFinishesWhenApproved() async throws {
        let launch = SessionLaunch(sessionKey: "s1", executable: try script("codex", fakeCodex), workingDirectory: "/tmp",
                                   environment: ProcessInfo.processInfo.environment, resumeID: nil)
        let session = CodexAppServerSession(launch: launch, capabilities: codexCapabilities())
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("Create hello.txt", options: TurnOptions())

        let asked = await log.waitFor { $0.contains { if case .approvalRequested = $0 { true } else { false } } }
        #expect(asked)
        guard case let .approvalRequested(request)? = log.events.first(where: { if case .approvalRequested = $0 { true } else { false } }) else { return }
        #expect(request.title == "Run “touch hello.txt”")
        #expect(request.allowsSessionApproval)
        #expect(session.agentSessionID == "th-1")

        session.respond(to: request, with: .allow)
        #expect(await log.waitFor { $0.contains(.finished(result: nil)) })
        #expect(log.events.contains(.sessionStarted(id: "th-1", model: "gpt-fake")))
        #expect(log.events.contains(.textDelta("Creating it.")))
        #expect(log.events.contains(.stepFinished(id: "c1", failed: false)))
        session.close()
    }

    // MARK: Questions (the helper, given to Codex)

    private static let questions = CodexQuestionRoute(
        configOverride: ApprovalBridgeHelper.codexConfigOverride(helperExecutable: "/Apps/Per \"ch\"/Perch", socketPath: "/tmp/p.sock"),
        environment: [ApprovalBridgeHelper.tokenVariable: "tok-c"], toolName: "mcp__notchy__ask_user")

    @Test func codexIsGivenTheHelperWithItsTokenKeptOffTheCommandLine() throws {
        let launch = SessionLaunch(sessionKey: "q1", executable: "/bin/true", workingDirectory: "/tmp", environment: ["PATH": "/bin"], resumeID: nil)
        let session = CodexAppServerSession(launch: launch, capabilities: codexCapabilities(), questions: Self.questions)
        let (arguments, environment) = session.serverLaunch
        #expect(arguments.count == 3 && arguments[0] == "app-server" && arguments[1] == "-c")
        let override = arguments[2]
        #expect(override.hasPrefix("mcp_servers.notchy={command=\"/Apps/Per \\\"ch\\\"/Perch\", args=[\"--notchy-approval-bridge\", \"/tmp/p.sock\"]"))
        #expect(override.contains("env_vars=[\"NOTCHY_APPROVAL_TOKEN\"]"))
        #expect(override.contains("default_tools_approval_mode=\"approve\""))
        #expect(override.contains("tool_timeout_sec=86400"))
        #expect(!arguments.joined().contains("tok-c"))
        #expect(environment == ["PATH": "/bin", "NOTCHY_APPROVAL_TOKEN": "tok-c"])

        let plain = CodexAppServerSession(launch: launch, capabilities: codexCapabilities()).serverLaunch
        #expect(plain.arguments == ["app-server"] && plain.environment == ["PATH": "/bin"])

        // Codex is told about the tool as the thread starts, and shows the call as a question.
        let params = CodexAppServerMapper.threadStartParams(cwd: "/p", model: nil, instructions: "Use mcp__notchy__ask_user")
        #expect(params["developerInstructions"] as? String == "Use mcp__notchy__ask_user")
        #expect(CodexAppServerMapper.threadStartParams(cwd: "/p", model: nil)["developerInstructions"] == nil)
        var mapper = CodexAppServerMapper()
        let started = mapper.events(method: "item/started", params: ["item": ["type": "mcpToolCall", "id": "q", "server": "notchy", "tool": "ask_user"]])
        #expect(started == [.stepStarted(id: "q", title: "Asking you a question", kind: .other)])
    }

    @Test func codexThatRejectsTheHelperStartsAgainWithoutIt() async throws {
        // An older Codex stops at startup on a setting it doesn't know.
        let picky = fakeCodex.replacingOccurrences(of: "import json, sys\n",
                                                   with: "import json, sys\nif \"-c\" in sys.argv: sys.stderr.write(\"unknown field\\n\"); sys.exit(1)\n")
        let launch = SessionLaunch(sessionKey: "q2", executable: try script("codex", picky), workingDirectory: "/tmp",
                                   environment: ProcessInfo.processInfo.environment, resumeID: nil)
        let session = CodexAppServerSession(launch: launch, capabilities: codexCapabilities(), questions: Self.questions)
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("Create hello.txt", options: TurnOptions())
        #expect(await log.waitFor { $0.contains { if case .approvalRequested = $0 { true } else { false } } })
        #expect(session.serverLaunch.arguments == ["app-server"])
        #expect(!log.events.contains { if case .failed = $0 { true } else { false } })
        session.close()
    }

    @Test func codexDeclinedCommandFailsThatStepOnly() async throws {
        let launch = SessionLaunch(sessionKey: "s2", executable: try script("codex", fakeCodex), workingDirectory: "/tmp",
                                   environment: ProcessInfo.processInfo.environment, resumeID: nil)
        let session = CodexAppServerSession(launch: launch, capabilities: codexCapabilities())
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("Create hello.txt", options: TurnOptions())
        #expect(await log.waitFor { $0.contains { if case .approvalRequested = $0 { true } else { false } } })
        if case let .approvalRequested(request)? = log.events.first(where: { if case .approvalRequested = $0 { true } else { false } }) {
            session.respond(to: request, with: .deny(reason: "Not now"))
            session.respond(to: request, with: .allow) // A second answer is ignored.
        }
        #expect(await log.waitFor { $0.contains(.finished(result: nil)) })
        #expect(log.events.contains(.stepFinished(id: "c1", failed: true)))
        session.close()
    }

    @Test func codexCancelInterruptsTheTurn() async throws {
        let launch = SessionLaunch(sessionKey: "s3", executable: try script("codex", fakeCodex), workingDirectory: "/tmp",
                                   environment: ProcessInfo.processInfo.environment, resumeID: "th-existing")
        let session = CodexAppServerSession(launch: launch, capabilities: codexCapabilities())
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("slow task", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.sessionStarted(id: "th-existing", model: "gpt-fake")) })
        try? await Task.sleep(for: .milliseconds(200))
        #expect(throws: AgentRuntimeError.turnInProgress) { try session.send("another", options: TurnOptions()) }
        session.cancel()
        #expect(await log.waitFor { $0.contains(.cancelled) })
        session.close()
    }

    @Test func claudeSessionStreamsAndReportsAUsageLimitFromItsExit() async throws {
        let ok = try script("claude-ok", #"""
        #!/bin/sh
        cat > /dev/null
        echo '{"type":"system","subtype":"init","session_id":"cs-1","model":"claude-test"}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"hi"}}}'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"hi"}'
        """#)
        let launch = SessionLaunch(sessionKey: "c1", executable: ok, workingDirectory: "/tmp", environment: [:], resumeID: nil)
        let session = ClaudeProviderSession(launch: launch, capabilities: .baseline(for: .claudeCode), approvals: nil)
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("hello", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.finished(result: "hi")) })
        #expect(log.events.contains(.textDelta("hi")))
        #expect(session.agentSessionID == "cs-1")

        let limited = try script("claude-limit", "#!/bin/sh\ncat > /dev/null\necho 'Claude AI usage limit reached' >&2\nexit 1\n")
        let second = ClaudeProviderSession(launch: SessionLaunch(sessionKey: "c2", executable: limited, workingDirectory: "/tmp",
                                                                 environment: [:], resumeID: nil),
                                           capabilities: .baseline(for: .claudeCode), approvals: nil)
        let log2 = EventLog()
        second.onEvent = { log2.events.append($0) }
        try second.send("hello", options: TurnOptions())
        #expect(await log2.waitFor { $0.contains(.usageLimitReached(message: "Claude AI usage limit reached")) })
    }

    private func keptClaude(_ key: String) throws -> (ClaudeProviderSession, EventLog) {
        var capabilities = ProviderCapabilities.baseline(for: .claudeCode)
        capabilities.keepsRunning = true
        let launch = SessionLaunch(sessionKey: key, executable: try script("claude", fakeClaude), workingDirectory: "/tmp",
                                   environment: [:], resumeID: nil)
        let session = ClaudeProviderSession(launch: launch, capabilities: capabilities, approvals: nil)
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        return (session, log)
    }

    /// The replies so far, as the fake wrote them: "<prompt> <count> from <pid> resumed=<bool>".
    private func replies(_ events: [AgentChatEvent]) -> [[String]] {
        events.compactMap { if case let .finished(result?) = $0 { result.components(separatedBy: " ") } else { nil } }
    }

    @Test func claudeKeepsOneProcessForTheConversation() async throws {
        let (session, log) = try keptClaude("k1")
        #expect(session.arguments(options: TurnOptions()).contains("--input-format"))
        try session.send("one", options: TurnOptions())
        #expect(throws: AgentRuntimeError.turnInProgress) { try session.send("early", options: TurnOptions()) }
        #expect(await log.waitFor { self.replies($0).count == 1 })
        try session.send("two", options: TurnOptions())
        #expect(await log.waitFor { self.replies($0).count == 2 })
        let (first, second) = (replies(log.events)[0], replies(log.events)[1])
        #expect(first[0...1] == ["one", "1"] && second[0...1] == ["two", "2"])
        #expect(first[3] == second[3]) // The same process answered both.
        #expect(log.events.contains(.textDelta(second.joined(separator: " "))))

        // Another model needs another process, which continues the conversation.
        try session.send("three", options: TurnOptions(model: "opus"))
        #expect(await log.waitFor { self.replies($0).count == 3 })
        let third = replies(log.events)[2]
        #expect(third[1] == "1" && third[3] != first[3] && third[4] == "resumed=True")
        session.close()
    }

    @Test func claudeKeptProcessSurvivesAStoppedTurnButNotAFailedOne() async throws {
        let (session, log) = try keptClaude("k2")
        try session.send("one", options: TurnOptions())
        #expect(await log.waitFor { self.replies($0).count == 1 })
        try session.send("slow", options: TurnOptions())
        try? await Task.sleep(for: .milliseconds(200))
        session.cancel()
        #expect(await log.waitFor { $0.last == .cancelled })
        try session.send("two", options: TurnOptions())
        #expect(await log.waitFor { self.replies($0).count == 2 })
        #expect(replies(log.events)[1][3] == replies(log.events)[0][3]) // Stopping a turn kept the process.

        try session.send("fail", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.failed(message: "Not logged in")) || $0.contains { if case .usageLimitReached = $0 { true } else { false } } })
        try session.send("three", options: TurnOptions())
        #expect(await log.waitFor { self.replies($0).count == 3 })
        #expect(replies(log.events)[2][3] != replies(log.events)[0][3])
        session.close()
    }

    @Test func claudeKeptProcessIsLetGoWhenUnusedAndStartedAgain() async throws {
        let (session, log) = try keptClaude("k3")
        session.idleLimit = .milliseconds(150)
        try session.send("one", options: TurnOptions())
        #expect(await log.waitFor { self.replies($0).count == 1 })
        try? await Task.sleep(for: .milliseconds(600))
        try session.send("two", options: TurnOptions())
        #expect(await log.waitFor { self.replies($0).count == 2 })
        let second = replies(log.events)[1]
        #expect(second[1] == "1" && second[3] != replies(log.events)[0][3] && second[4] == "resumed=True")
        #expect(!log.events.contains(.cancelled))
        session.close()
    }

    @Test func narratorAnswersInOrderAndALateAnswerIsNotTakenForTheNext() async throws {
        let narrator = ClaudeNarrator(executable: try script("narrator", fakeNarrator), environment: [:])
        #expect(await narrator.ask("one") == "ONE")
        // Too slow: given up on. Its answer, when it comes, belongs to nobody.
        #expect(await narrator.ask("slow two", timeout: .milliseconds(150)) == nil)
        #expect(await narrator.ask("three") == "THREE")
        #expect(await narrator.ask("fail four") == nil)
        #expect(await narrator.ask("five") == "FIVE")
        narrator.close()
    }

    @Test func narratorThatCannotStartIsNotStartedAgain() async throws {
        let narrator = ClaudeNarrator(executable: try script("narrator", fakeNarrator), environment: ["BROKEN": "1"])
        #expect(await narrator.ask("one", timeout: .seconds(3)) == nil)
        #expect(await narrator.ask("two", timeout: .seconds(3)) == nil)
        #expect(ClaudeNarrator.arguments(model: "haiku").contains("--setting-sources"))
        narrator.close()
    }

    @Test func claudeCancelEndsTheTurnAsCancelled() async throws {
        let slow = try script("claude-slow", "#!/bin/sh\ncat > /dev/null\nsleep 30\n")
        let session = ClaudeProviderSession(launch: SessionLaunch(sessionKey: "c3", executable: slow, workingDirectory: "/tmp",
                                                                  environment: [:], resumeID: nil),
                                            capabilities: .baseline(for: .claudeCode), approvals: nil)
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("hello", options: TurnOptions())
        try? await Task.sleep(for: .milliseconds(200))
        session.cancel()
        #expect(await log.waitFor { $0 == [.cancelled] })
    }
}
