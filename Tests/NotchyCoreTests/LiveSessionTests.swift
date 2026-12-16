import Foundation
import Testing
@testable import NotchyCore

@Suite("Live sessions from agent logs")
struct LiveSessionTests {
    private func log(_ objects: [[String: Any]]) -> Data {
        let lines = objects.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private func claudeLine(_ type: String, _ time: String, _ message: [String: Any]? = nil,
                            extra: [String: Any] = [:]) -> [String: Any] {
        var object: [String: Any] = ["type": type, "timestamp": time, "sessionId": "abc-123",
                                     "cwd": "/Users/me/Projects/shop", "entrypoint": "claude-vscode",
                                     "uuid": UUID().uuidString]
        if let message { object["message"] = message }
        return object.merging(extra) { $1 }
    }

    private let modified = Date(timeIntervalSince1970: 2_000_000_000)

    @Test("A Claude Code turn running a command is working, on that command")
    func claudeWorking() throws {
        let data = log([
            claudeLine("user", "2026-12-13T10:00:00.000Z", ["role": "user", "content": "Run the tests"]),
            claudeLine("assistant", "2026-12-13T10:00:02.000Z",
                       ["role": "assistant", "stop_reason": "tool_use",
                        "content": [["type": "tool_use", "id": "t1", "name": "Read", "input": ["file_path": "/x/Package.swift"]]]]),
            claudeLine("user", "2026-12-13T10:00:03.000Z",
                       ["role": "user", "content": [["type": "tool_result", "tool_use_id": "t1", "content": "ok"]]]),
            claudeLine("assistant", "2026-12-13T10:00:04.000Z",
                       ["role": "assistant", "stop_reason": "tool_use",
                        "content": [["type": "tool_use", "id": "t2", "name": "Bash", "input": ["command": "swift test"]]]]),
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/abc-123.jsonl", modified: modified))
        #expect(session.id == "abc-123")
        #expect(session.isWorking)
        #expect(session.host == "VS Code")
        #expect(session.projectName == "shop")
        #expect(session.turn.prompt == "Run the tests")
        #expect(session.turn.steps.count == 2)
        #expect(session.turn.currentStep?.kind == .command)
        #expect(session.stepStarted == LiveSessionLog.date("2026-12-13T10:00:04.000Z"))
        #expect(NotchActivity.from(session.turn).kind == .terminal)
    }

    @Test("A Claude Code turn that ended is done, with its reply")
    func claudeDone() throws {
        let data = log([
            claudeLine("user", "2026-12-13T10:00:00.000Z", ["role": "user", "content": "Say hi"]),
            claudeLine("assistant", "2026-12-13T10:00:02.000Z",
                       ["role": "assistant", "stop_reason": "end_turn", "content": [["type": "text", "text": "Hi there"]]]),
            ["type": "ai-title", "aiTitle": "Greeting", "sessionId": "abc-123"],
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/abc-123.jsonl", modified: modified))
        #expect(!session.isWorking)
        #expect(session.turn.phase == .done)
        #expect(session.turn.text == "Hi there")
        #expect(session.title == "Greeting")
    }

    @Test("An interrupted Claude Code turn is stopped; a new prompt starts a fresh turn")
    func claudeInterruptedThenNew() throws {
        let interrupted = log([
            claudeLine("user", "2026-12-13T10:00:00.000Z", ["role": "user", "content": "Refactor it"]),
            claudeLine("assistant", "2026-12-13T10:00:01.000Z",
                       ["role": "assistant", "content": [["type": "tool_use", "id": "t1", "name": "Edit", "input": ["file_path": "/a.swift"]]]]),
            claudeLine("user", "2026-12-13T10:00:05.000Z", ["role": "user", "content": [["type": "text", "text": "[Request interrupted by user]"]]]),
        ])
        let stopped = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: interrupted, path: "/p/s.jsonl", modified: modified))
        #expect(stopped.turn.phase == .stopped)

        var objects = try JSONSerialization.jsonObject(with: Data("[\(String(data: interrupted, encoding: .utf8)!.split(separator: "\n").joined(separator: ","))]".utf8)) as! [[String: Any]]
        objects.append(claudeLine("user", "2026-12-13T10:01:00.000Z", ["role": "user", "content": "Try again"]))
        let again = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: log(objects), path: "/p/s.jsonl", modified: modified))
        #expect(again.isWorking)
        #expect(again.turn.prompt == "Try again")
        #expect(again.turn.steps.isEmpty)
    }

    @Test("Subagent lines and tool results don't start turns")
    func claudeSidechain() throws {
        let data = log([
            claudeLine("user", "2026-12-13T10:00:00.000Z", ["role": "user", "content": "Explore"]),
            claudeLine("user", "2026-12-13T10:00:01.000Z", ["role": "user", "content": "Subagent prompt"], extra: ["isSidechain": true]),
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/s.jsonl", modified: modified))
        #expect(session.turn.prompt == "Explore")
    }

    @Test("A log with no prompt yet has no live session")
    func claudeEmpty() {
        let data = log([["type": "ai-title", "aiTitle": "x"]])
        #expect(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/s.jsonl", modified: modified) == nil)
    }

    @Test("A Codex task in progress is working, on the call without output")
    func codexWorking() throws {
        let data = log([
            ["timestamp": "2026-12-13T10:00:00.000Z", "type": "session_meta",
             "payload": ["id": "019a-codex", "cwd": "/Users/me/api", "originator": "codex_vscode"]],
            ["timestamp": "2026-12-13T10:00:01.000Z", "type": "event_msg", "payload": ["type": "task_started", "turn_id": "turn1"]],
            ["timestamp": "2026-12-13T10:00:01.100Z", "type": "event_msg",
             "payload": ["type": "item_completed", "item": ["type": "UserMessage", "content": [["type": "text", "text": "Fix the build"]]]]],
            ["timestamp": "2026-12-13T10:00:03.000Z", "type": "event_msg",
             "payload": ["type": "item_completed", "item": ["type": "CommandExecution", "id": "exec-1",
                                                            "command": ["/bin/zsh", "-lc", "ls"], "exit_code": 0]]],
            ["timestamp": "2026-12-13T10:00:04.000Z", "type": "response_item",
             "payload": ["type": "function_call", "name": "shell", "call_id": "c2",
                         "arguments": #"{"command":["bash","-lc","cargo build"]}"#]],
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "codex", tail: data, path: "/p/rollout-x.jsonl", modified: modified))
        #expect(session.id == "019a-codex")
        #expect(session.host == "VS Code")
        #expect(session.isWorking)
        #expect(session.turn.prompt == "Fix the build")
        #expect(session.turn.currentStep?.title == "Running “cargo build”")
        #expect(session.turn.steps.first?.state == .done)
    }

    @Test("A completed Codex task is done with its last message")
    func codexDone() throws {
        let data = log([
            ["timestamp": "2026-12-13T10:00:01.000Z", "type": "event_msg", "payload": ["type": "task_started", "turn_id": "t"]],
            ["timestamp": "2026-12-13T10:00:05.000Z", "type": "event_msg",
             "payload": ["type": "task_complete", "last_agent_message": "All green."]],
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "codex", tail: data, path: "/p/rollout-x.jsonl", modified: modified))
        #expect(session.turn.phase == .done)
        #expect(session.turn.text == "All green.")
    }

    @Test("A working session whose log went quiet long ago no longer counts as live")
    func quiet() throws {
        let data = log([claudeLine("user", "2026-12-13T10:00:00.000Z", ["role": "user", "content": "Go"])])
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/s.jsonl", modified: modified))
        let start = try #require(LiveSessionLog.date("2026-12-13T10:00:00.000Z"))
        #expect(session.isLive(at: start.addingTimeInterval(60)))
        #expect(!session.isLive(at: start.addingTimeInterval(LiveSession.quietLimit + 1)))
    }

    @Test("Reading a file's tail skips the partial first line")
    func tailRead() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let filler = claudeLine("assistant", "2026-12-13T09:00:00.000Z",
                                ["role": "assistant", "content": [["type": "text", "text": String(repeating: "x", count: 1000)]]])
        var objects = Array(repeating: filler, count: LiveSessionLog.tailLimit / 900)
        objects.append(claudeLine("user", "2026-12-13T10:00:00.000Z", ["role": "user", "content": "Latest"]))
        let url = folder.appendingPathComponent("s.jsonl")
        try log(objects).write(to: url)
        let session = try #require(LiveSessionLog.read(agentID: "claude-code", path: url.path, modified: modified))
        #expect(session.turn.prompt == "Latest")
    }
}

@Suite("Live sessions: long turns")
struct LiveSessionLongTurnTests {
    @Test("A turn that began before the tail is still working, titled from the last noted prompt")
    func partialTurn() throws {
        let lines: [[String: Any]] = [
            ["type": "last-prompt", "lastPrompt": "Build the live page", "sessionId": "s1"],
            ["type": "assistant", "timestamp": "2026-12-13T10:00:02.000Z", "sessionId": "s1", "cwd": "/x/app",
             "message": ["role": "assistant", "stop_reason": "tool_use",
                         "content": [["type": "tool_use", "id": "t9", "name": "Grep", "input": ["pattern": "Live"]]]]],
        ]
        let data = Data(lines.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
            .joined(separator: "\n").utf8)
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/s1.jsonl", modified: .now))
        #expect(session.isWorking)
        #expect(session.turn.prompt == "Build the live page")
        #expect(session.turn.currentStep?.kind == .search)
    }
}

@Suite("Live sessions: turns without a typed prompt")
struct LiveSessionContinuationTests {
    private func data(_ lines: [[String: Any]]) -> Data {
        Data(lines.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
            .joined(separator: "\n").utf8)
    }

    private func assistant(_ id: String, _ time: String, _ block: [String: Any], stop: String?) -> [String: Any] {
        var message: [String: Any] = ["id": id, "role": "assistant", "content": [block]]
        if let stop { message["stop_reason"] = stop }
        return ["type": "assistant", "timestamp": time, "sessionId": "s", "message": message]
    }

    @Test("A reply's later blocks stay in the turn it ended")
    func sameMessage() throws {
        let log = data([
            ["type": "user", "timestamp": "2026-12-15T10:00:00.000Z", "sessionId": "s",
             "message": ["role": "user", "content": "Hi"]],
            assistant("m1", "2026-12-15T10:00:01.000Z", ["type": "thinking", "thinking": "…"], stop: "end_turn"),
            assistant("m1", "2026-12-15T10:00:01.100Z", ["type": "text", "text": "Hello"], stop: "end_turn"),
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: log, path: "/p/s.jsonl", modified: .now))
        #expect(session.turn.phase == .done)
        #expect(session.turn.prompt == "Hi")
        #expect(session.turn.text == "Hello")
    }

    @Test("Work after a finished turn, with no typed prompt, is a new working turn")
    func continued() throws {
        let log = data([
            ["type": "user", "timestamp": "2026-12-15T10:00:00.000Z", "sessionId": "s",
             "message": ["role": "user", "content": "Build it"]],
            assistant("m1", "2026-12-15T10:00:01.000Z", ["type": "text", "text": "Started in the background."], stop: "end_turn"),
            assistant("m2", "2026-12-15T10:05:00.000Z",
                      ["type": "tool_use", "id": "t1", "name": "Bash", "input": ["command": "cat out.txt"]], stop: "tool_use"),
        ])
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: log, path: "/p/s.jsonl", modified: .now))
        #expect(session.isWorking)
        #expect(session.turn.currentStep?.kind == .command)
    }
}

@Suite("Live sessions: where they run")
struct LiveSessionHostTests {
    @Test("A VS Code session continued from Perch still says VS Code")
    func hostKept() throws {
        let lines: [[String: Any]] = [
            ["type": "user", "timestamp": "2026-12-17T10:00:00.000Z", "sessionId": "s", "entrypoint": "claude-vscode",
             "message": ["role": "user", "content": "Start"]],
            ["type": "user", "timestamp": "2026-12-17T10:01:00.000Z", "sessionId": "s", "entrypoint": "sdk-cli",
             "message": ["role": "user", "content": "From the notch"]],
        ]
        let data = Data(lines.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
            .joined(separator: "\n").utf8)
        let session = try #require(LiveSessionLog.parse(agentID: "claude-code", tail: data, path: "/p/s.jsonl", modified: .now))
        #expect(session.host == "VS Code")
        #expect(session.turn.prompt == "From the notch")
    }
}
