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
