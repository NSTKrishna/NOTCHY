import Foundation
import Testing
@testable import NotchyCore

// MARK: - The protocol, message by message

@Test func acpSessionIsMadeWithTheHelperAndItsTokenOverStandardInput() {
    let helper = HelperRoute(command: "/Apps/Perch", arguments: ["--notchy-approval-bridge", "/tmp/p.sock"],
                             environment: ["NOTCHY_APPROVAL_TOKEN": "tok"])
    let params = ACPMapper.sessionParams(cwd: "/p", helper: helper)
    let server = (params["mcpServers"] as? [[String: Any]])?.first
    #expect(params["cwd"] as? String == "/p" && params["sessionId"] == nil)
    #expect(server?["name"] as? String == "notchy" && server?["command"] as? String == "/Apps/Perch")
    #expect(server?["args"] as? [String] == ["--notchy-approval-bridge", "/tmp/p.sock"])
    #expect((server?["env"] as? [[String: String]]) == [["name": "NOTCHY_APPROVAL_TOKEN", "value": "tok"]])
    #expect((ACPMapper.sessionParams(cwd: "/p", helper: nil, sessionID: "s9")["mcpServers"] as? [Any])?.isEmpty == true)
    #expect(ACPMapper.sessionParams(cwd: "/p", helper: nil, sessionID: "s9")["sessionId"] as? String == "s9")
    // Perch lends the agent no files or terminal of its own.
    let client = ACPMapper.initializeParams(version: "1")["clientCapabilities"] as? [String: Any]
    #expect(client?["terminal"] as? Bool == false)
    #expect((ACPMapper.promptParams(sessionID: "s", text: "hi", preface: "first")["prompt"] as? [[String: String]])?.map { $0["text"] } == ["first", "hi"])
}

@Test func acpUpdatesBecomeTextAndSteps() {
    var mapper = ACPMapper()
    func chunk(_ text: String) -> [String: Any] { ["sessionUpdate": "agent_message_chunk", "content": ["type": "text", "text": text]] }
    #expect(mapper.events(update: chunk("Looking.")) == [.textDelta("Looking.")])
    #expect(mapper.events(update: ["sessionUpdate": "agent_thought_chunk", "content": ["type": "text", "text": "hm"]]) == [])
    #expect(mapper.events(update: ["sessionUpdate": "tool_call", "toolCallId": "t1", "title": "Read main.swift", "kind": "read", "status": "pending"])
        == [.stepStarted(id: "t1", title: "Read main.swift", kind: .read)])
    #expect(mapper.events(update: ["sessionUpdate": "tool_call_update", "toolCallId": "t1", "status": "in_progress"]) == [])
    #expect(mapper.events(update: ["sessionUpdate": "tool_call_update", "toolCallId": "t1", "status": "completed"]) == [.stepFinished(id: "t1", failed: false)])
    // Text after a tool call is a new block.
    #expect(mapper.events(update: chunk("Done.")) == [.textBlockStarted, .textDelta("Done.")])
    #expect(mapper.events(update: chunk(" Really.")) == [.textDelta(" Really.")])
    // An update for a call never announced still shows, and Perch's own tool reads as a question.
    #expect(mapper.events(update: ["sessionUpdate": "tool_call_update", "toolCallId": "t2", "status": "failed"])
        == [.stepStarted(id: "t2", title: "Using a tool", kind: .other), .stepFinished(id: "t2", failed: true)])
    #expect(mapper.events(update: ["sessionUpdate": "tool_call", "toolCallId": "t3", "title": "ask_user (notchy MCP Server)", "kind": "other"])
        == [.stepStarted(id: "t3", title: "Asking you a question", kind: .other)])
}

@Test func acpPermissionRequestsBecomeApprovalsAndAnswersPickFromTheOptions() {
    let options: [[String: Any]] = [["optionId": "a1", "name": "Allow", "kind": "allow_once"],
                                    ["optionId": "aa", "name": "Always", "kind": "allow_always"],
                                    ["optionId": "r1", "name": "Reject", "kind": "reject_once"]]
    let params: [String: Any] = ["sessionId": "s", "options": options,
                                 "toolCall": ["toolCallId": "t", "title": "swift test", "kind": "execute",
                                              "rawInput": ["command": "swift test", "description": "Run the tests"]]]
    let request = ACPMapper.approvalRequest(params: params, requestID: "7", sessionKey: "k", provider: .gemini, now: .now)
    #expect(request.kind == .command && request.title == "swift test" && request.detail == "swift test")
    #expect(request.reason == "Run the tests" && request.allowsSessionApproval && request.provider == .gemini)
    #expect(request.id == "k#7")
    let edit = ACPMapper.approvalRequest(params: ["toolCall": ["title": "Edit a.swift", "kind": "edit", "locations": [["path": "/p/a.swift"]]],
                                                  "options": [options[0]]], requestID: "8", sessionKey: "k", provider: .cursor, now: .now)
    #expect(edit.kind == .fileChange && edit.detail == "/p/a.swift" && !edit.allowsSessionApproval)

    func picked(_ decision: ApprovalDecision, _ options: [[String: Any]]) -> String? {
        let outcome = ACPMapper.permissionResult(decision, options: options)["outcome"] as? [String: Any]
        return outcome?["optionId"] as? String ?? outcome?["outcome"] as? String
    }
    #expect(picked(.allow, options) == "a1")
    #expect(picked(.allowForSession, options) == "aa")
    #expect(picked(.deny(reason: "no"), options) == "r1")
    // With no way to say no on offer, nothing is chosen, and nothing runs.
    #expect(picked(.deny(reason: "no"), [options[0]]) == "cancelled")
    #expect(picked(.allow, [options[2]]) == "cancelled")
}

@Test func geminiAndCursorAreDrivenThroughACPWhenTheirCLISpeaksIt() {
    #expect(AgentChatBackend(agentID: "gemini-cli") == .gemini && AgentChatBackend(agentID: "cursor") == .cursor)
    #expect(AgentChatBackend.gemini.speaksACP && AgentChatBackend.cursor.speaksACP && !AgentChatBackend.codex.speaksACP)
    #expect(AgentChatBackend.gemini.arguments(sessionID: nil, workingDirectory: "/p") == ["--acp", "--skip-trust"])
    #expect(AgentChatBackend.cursor.arguments(sessionID: nil, workingDirectory: "/p") == ["acp"])
    #expect(ProviderCapabilities.detect(.gemini, help: "      --acp   Starts the agent in ACP mode").approvals)
    #expect(!ProviderCapabilities.detect(.gemini, help: "  -p, --prompt").approvals)
    #expect(ProviderCapabilities.detect(.cursor, help: "Commands:\n  acp      Run as an ACP server\n  login").approvals)
    #expect(!ProviderCapabilities.detect(.cursor, help: "Commands:\n  login\n  --accept  x").approvals)
}

// MARK: - A session against a stand-in agent (integration)

/// A stand-in ACP agent: the handshake, loading an earlier session with a replay, a turn with
/// text, a tool call that needs permission and a call to ask_user that does too, and cancelling.
private let fakeAgent = #"""
#!/usr/bin/python3
import json, sys
def send(o): o["jsonrpc"] = "2.0"; sys.stdout.write(json.dumps(o) + "\n"); sys.stdout.flush()
def update(u): send({"method": "session/update", "params": {"sessionId": "se-1", "update": u}})
OPTIONS = [{"optionId": "yes", "name": "Allow", "kind": "allow_once"}, {"optionId": "no", "name": "Reject", "kind": "reject_once"}]
prompt_id = None; servers = []
for line in sys.stdin:
    m = json.loads(line); method = m.get("method"); i = m.get("id")
    if method == "initialize":
        send({"id": i, "result": {"protocolVersion": 1, "agentCapabilities": {"loadSession": True}}})
    elif method == "session/new":
        servers = m["params"]["mcpServers"]
        send({"id": i, "result": {"sessionId": "se-1"}})
    elif method == "session/load":
        if m["params"]["sessionId"] == "gone": send({"id": i, "error": {"code": -32002, "message": "Session not found"}}); continue
        update({"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "OLD REPLY"}})
        send({"id": i, "result": None})
    elif method == "session/prompt":
        prompt_id = i; blocks = [b["text"] for b in m["params"]["prompt"]]
        if "slow" in blocks[-1]: continue
        update({"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "%d blocks, %d servers." % (len(blocks), len(servers))}})
        update({"sessionUpdate": "tool_call", "toolCallId": "q1", "title": "ask_user (notchy MCP Server)", "kind": "other", "status": "pending"})
        send({"id": 98, "method": "session/request_permission", "params": {"sessionId": "se-1", "options": OPTIONS,
              "toolCall": {"toolCallId": "q1", "title": "ask_user (notchy MCP Server)", "kind": "other"}}})
    elif i == 98 and method is None:
        update({"sessionUpdate": "tool_call_update", "toolCallId": "q1", "status": "completed" if m["result"]["outcome"].get("optionId") == "yes" else "failed"})
        update({"sessionUpdate": "tool_call", "toolCallId": "c1", "title": "touch hello.txt", "kind": "execute", "status": "pending"})
        send({"id": 99, "method": "session/request_permission", "params": {"sessionId": "se-1", "options": OPTIONS,
              "toolCall": {"toolCallId": "c1", "title": "touch hello.txt", "kind": "execute", "rawInput": {"command": "touch hello.txt"}}}})
    elif i == 99 and method is None:
        allowed = m["result"]["outcome"].get("optionId") == "yes"
        update({"sessionUpdate": "tool_call_update", "toolCallId": "c1", "status": "completed" if allowed else "failed"})
        update({"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "Finished."}})
        send({"id": prompt_id, "result": {"stopReason": "end_turn"}})
    elif method == "session/cancel":
        send({"id": prompt_id, "result": {"stopReason": "cancelled"}})
"""#

private func script(_ body: String) throws -> String {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-test-\(UUID().uuidString.prefix(8))-acp")
    try body.write(to: url, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    return url.path
}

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
    var approval: ApprovalRequest? {
        for case let .approvalRequested(request) in events { return request }
        return nil
    }
}

private let capabilities = ProviderCapabilities.baseline(for: .gemini)
private let helper = HelperRoute(command: "/x/Perch", arguments: ["--notchy-approval-bridge", "/tmp/s"], environment: ["NOTCHY_APPROVAL_TOKEN": "t"])

@Suite(.serialized)
@MainActor
struct ACPSessionTests {
    private func session(_ body: String = fakeAgent, key: String, resume: String? = nil, helper: HelperRoute? = helper) throws -> ACPSession {
        ACPSession(provider: .gemini,
                   launch: SessionLaunch(sessionKey: key, executable: try script(body), workingDirectory: "/tmp",
                                         environment: ProcessInfo.processInfo.environment, resumeID: resume),
                   capabilities: capabilities, helper: helper)
    }

    @Test func turnAsksThroughPerchWithoutApprovalThenWaitsForACommandToBeAllowed() async throws {
        let session = try session(key: "a1")
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("Create hello.txt", options: TurnOptions())

        #expect(await log.waitFor { _ in log.approval != nil })
        let request = try #require(log.approval)
        // Only the command asked: ask_user was let through by itself.
        #expect(request.title == "touch hello.txt" && request.kind == .command && request.detail == "touch hello.txt")
        #expect(log.events.filter { if case .approvalRequested = $0 { true } else { false } }.count == 1)
        #expect(log.events.contains(.stepStarted(id: "q1", title: "Asking you a question", kind: .other)))
        #expect(log.events.contains(.stepFinished(id: "q1", failed: false)))
        // The first prompt carries the note about ask_user, and the session the helper.
        #expect(log.events.contains(.textDelta("2 blocks, 1 servers.")))
        #expect(log.events.contains(.sessionStarted(id: "se-1", model: nil)))

        session.respond(to: request, with: .allow)
        session.respond(to: request, with: .deny(reason: "late")) // A second answer is ignored.
        #expect(await log.waitFor { $0.contains(.finished(result: nil)) })
        #expect(log.events.contains(.stepFinished(id: "c1", failed: false)))
        #expect(log.events.contains(.textDelta("Finished.")))

        // The next turn in the same process says nothing about ask_user again.
        log.events = []
        try session.send("Again", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.textDelta("1 blocks, 1 servers.")) })
        session.close()
    }

    @Test func deniedCommandFailsThatStepAndWithoutAHelperAskUserNeedsApprovalLikeAnyTool() async throws {
        let session = try session(key: "a2", helper: nil)
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("Create hello.txt", options: TurnOptions())
        #expect(await log.waitFor { _ in log.approval != nil })
        #expect(log.approval?.title == "Asking you a question")
        #expect(log.events.contains(.textDelta("1 blocks, 0 servers.")))
        session.respond(to: try #require(log.approval), with: .deny(reason: "no"))
        #expect(await log.waitFor { $0.contains(.stepFinished(id: "q1", failed: true)) })
        session.close()
    }

    @Test func cancelEndsTheTurnAsCancelled() async throws {
        let session = try session(key: "a3")
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("slow", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.sessionStarted(id: "se-1", model: nil)) })
        try await Task.sleep(for: .milliseconds(100))
        session.cancel()
        #expect(await log.waitFor { $0.contains(.cancelled) })
        // And the session is good for another turn.
        #expect(throws: Never.self) { try session.send("slow", options: TurnOptions()) }
        session.close()
    }

    @Test func earlierConversationIsLoadedWithoutShowingItsReplayOrStartedAfreshIfGone() async throws {
        let resumed = try session(key: "a4", resume: "se-1")
        let log = EventLog()
        resumed.onEvent = { log.events.append($0) }
        try resumed.send("slow", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.sessionStarted(id: "se-1", model: nil)) })
        #expect(!log.events.contains(.textDelta("OLD REPLY")))
        resumed.close()

        let gone = try session(key: "a5", resume: "gone")
        let second = EventLog()
        gone.onEvent = { second.events.append($0) }
        try gone.send("slow", options: TurnOptions())
        #expect(await second.waitFor { $0.contains(.sessionStarted(id: "se-1", model: nil)) })
        #expect(gone.agentSessionID == "se-1")
        gone.close()
    }

    @Test func agentThatRefusesTheAccountFailsTheTurnWithItsOwnWords() async throws {
        let refusing = fakeAgent.replacingOccurrences(
            of: #"send({"id": i, "result": {"sessionId": "se-1"}})"#,
            with: #"send({"id": i, "error": {"code": -32000, "message": "This client is no longer supported."}})"#)
        let session = try session(refusing, key: "a6")
        let log = EventLog()
        session.onEvent = { log.events.append($0) }
        try session.send("hi", options: TurnOptions())
        #expect(await log.waitFor { $0.contains(.failed(message: "This client is no longer supported.")) })
        // Not stuck: the next try starts a turn again.
        #expect(throws: Never.self) { try session.send("hi", options: TurnOptions()) }
        session.close()
    }
}
