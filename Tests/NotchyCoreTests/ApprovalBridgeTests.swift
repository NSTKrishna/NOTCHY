import Foundation
import Testing
@testable import NotchyCore

// Integration tests: a real Unix socket between the broker and the helper, with the helper's
// stdin/stdout on pipes, exactly as Claude Code drives it.

private final class Lines: @unchecked Sendable {
    /// Keeps the helper's pipes open for as long as the test reads them (a freed `Pipe` closes them).
    var pipes: [Pipe] = []
    private let lock = NSLock()
    private var buffer = Data()
    private var lines: [[String: Any]] = []

    func append(_ data: Data) {
        lock.withLock {
            buffer.append(data)
            while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
                let line = buffer[buffer.startIndex..<newline]
                buffer.removeSubrange(buffer.startIndex...newline)
                if let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any] { lines.append(object) }
            }
        }
    }

    func waitFor(id: Int, seconds: Double = 5) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if let found = lock.withLock({ lines.first { ($0["id"] as? Int) == id } }) { return found }
            Thread.sleep(forTimeInterval: 0.02)
        }
        return nil
    }
}

private struct Harness {
    let broker: ApprovalBroker
    let input: Pipe
    let output: Lines
    let done: DispatchSemaphore

    func send(_ message: [String: Any]) {
        var data = try! JSONSerialization.data(withJSONObject: message)
        data.append(UInt8(ascii: "\n"))
        input.fileHandleForWriting.write(data)
    }

    /// The permission decision text in a tool result.
    static func decision(_ reply: [String: Any]?) -> [String: Any]? {
        guard let content = ((reply?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first,
              let text = content["text"] as? String else { return nil }
        return try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]
    }
}

private func socketPath() -> String {
    (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-\(UUID().uuidString.prefix(8)).sock")
}

private func startHelper(socket: String, token: String) -> (Pipe, Lines, DispatchSemaphore) {
    let input = Pipe(), output = Pipe(), lines = Lines(), done = DispatchSemaphore(value: 0)
    lines.pipes = [input, output]
    output.fileHandleForReading.readabilityHandler = { lines.append($0.availableData) }
    let reader = input.fileHandleForReading, writer = output.fileHandleForWriting
    Thread.detachNewThread {
        ApprovalBridgeHelper.run(input: reader, output: writer, socketPath: socket, token: token)
        done.signal()
    }
    return (input, lines, done)
}

private func makeHarness(token: String = "tok-1", decide: @escaping @Sendable (BridgeRequest) -> BridgeDecision?) throws -> Harness {
    let path = socketPath()
    let broker = ApprovalBroker(socketPath: path)
    broker.onRequest = { request, reply in
        if let decision = decide(request) { reply(decision) }
    }
    try broker.start()
    let (input, lines, done) = startHelper(socket: path, token: token)
    return Harness(broker: broker, input: input, output: lines, done: done)
}

@Suite(.serialized)
struct ApprovalBridgeTests {
    @Test func helperSpeaksMCPAndListsTheApprovalTool() throws {
        let harness = try makeHarness { _ in .allow }
        defer { harness.broker.stop() }
        harness.send(["jsonrpc": "2.0", "id": 1, "method": "initialize", "params": ["protocolVersion": "2025-06-18"]])
        let initialized = harness.output.waitFor(id: 1)
        #expect((initialized?["result"] as? [String: Any])?["protocolVersion"] as? String == "2025-06-18")
        harness.send(["jsonrpc": "2.0", "method": "notifications/initialized"])
        harness.send(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
        let tools = (harness.output.waitFor(id: 2)?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        #expect(tools?.first?["name"] as? String == "approve")
        harness.input.fileHandleForWriting.closeFile()
        #expect(harness.done.wait(timeout: .now() + 5) == .success)
    }

    @Test func approvedRequestReturnsAllowWithTheOriginalInput() throws {
        let received = Box<BridgeRequest>()
        let harness = try makeHarness { request in received.value = request; return .allow }
        defer { harness.broker.stop() }
        harness.send(["jsonrpc": "2.0", "id": 7, "method": "tools/call", "params": [
            "name": "approve",
            "arguments": ["tool_name": "Write", "input": ["file_path": "/p/a.txt", "content": "hi"], "tool_use_id": "tu-1"],
        ]])
        let decision = Harness.decision(harness.output.waitFor(id: 7))
        #expect(decision?["behavior"] as? String == "allow")
        #expect((decision?["updatedInput"] as? [String: Any])?["file_path"] as? String == "/p/a.txt")
        #expect(received.value?.token == "tok-1")
        #expect(received.value?.toolName == "Write")
        #expect(received.value?.toolUseID == "tu-1")
    }

    @Test func deniedRequestReturnsDenyWithTheReason() throws {
        let harness = try makeHarness { _ in .deny("Not in this repo") }
        defer { harness.broker.stop() }
        harness.send(["jsonrpc": "2.0", "id": 3, "method": "tools/call",
                      "params": ["name": "approve", "arguments": ["tool_name": "Bash", "input": ["command": "rm -rf /"]]]])
        let decision = Harness.decision(harness.output.waitFor(id: 3))
        #expect(decision?["behavior"] as? String == "deny")
        #expect(decision?["message"] as? String == "Not in this repo")
    }

    @Test func helperDeniesWhenNOTCHYIsNotRunning() throws {
        let (input, lines, done) = startHelper(socket: socketPath(), token: "t") // No broker listening.
        var data = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 4, "method": "tools/call",
                                                                "params": ["arguments": ["tool_name": "Edit", "input": [String: Any]()]]])
        data.append(UInt8(ascii: "\n"))
        input.fileHandleForWriting.write(data)
        #expect(Harness.decision(lines.waitFor(id: 4))?["behavior"] as? String == "deny")
        input.fileHandleForWriting.closeFile()
        #expect(done.wait(timeout: .now() + 5) == .success)
    }

    @Test func pendingRequestIsDeniedWhenNOTCHYGoesAway() throws {
        let harness = try makeHarness { _ in nil } // Never decides.
        harness.send(["jsonrpc": "2.0", "id": 5, "method": "tools/call",
                      "params": ["arguments": ["tool_name": "Edit", "input": ["file_path": "x"]]]])
        Thread.sleep(forTimeInterval: 0.3)
        harness.broker.stop()
        let decision = Harness.decision(harness.output.waitFor(id: 5))
        #expect(decision?["behavior"] as? String == "deny")
    }

    // MARK: ask_user

    /// The plain text of a tool result.
    private static func text(_ reply: [String: Any]?) -> String? {
        (((reply?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first)?["text"] as? String
    }

    @Test func helperListsTheQuestionToolBesideTheApprovalTool() throws {
        let harness = try makeHarness { _ in .allow }
        defer { harness.broker.stop() }
        harness.send(["jsonrpc": "2.0", "id": 2, "method": "tools/list"])
        let tools = (harness.output.waitFor(id: 2)?["result"] as? [String: Any])?["tools"] as? [[String: Any]]
        #expect(tools?.map { $0["name"] as? String } == ["approve", "ask_user"])
        let schema = tools?.last?["inputSchema"] as? [String: Any]
        #expect(schema?["required"] as? [String] == ["question"])
    }

    @Test func questionReachesTheBrokerAndTheAnswerComesBackAsText() throws {
        let asked = Box<BridgeQuestion>()
        let harness = try makeHarness { _ in .allow }
        defer { harness.broker.stop() }
        harness.broker.onQuestion = { question, reply in asked.value = question; reply(.answer("Postgres")) }
        harness.send(["jsonrpc": "2.0", "id": 21, "method": "tools/call", "params": [
            "name": "ask_user",
            "arguments": ["question": "Which database?", "options": ["SQLite", ["label": "Postgres", "description": "x"]]],
        ]])
        let reply = harness.output.waitFor(id: 21)
        #expect(Self.text(reply) == "Postgres")
        #expect((reply?["result"] as? [String: Any])?["isError"] == nil)
        #expect(asked.value == BridgeQuestion(token: "tok-1", requestID: "21", question: "Which database?",
                                              options: ["SQLite", "Postgres"]))
    }

    @Test func skippedQuestionTellsTheAgentToCarryOn() throws {
        let harness = try makeHarness { _ in .allow }
        defer { harness.broker.stop() }
        harness.broker.onQuestion = { _, reply in reply(.unanswered("The user skipped the question.")) }
        harness.send(["jsonrpc": "2.0", "id": 22, "method": "tools/call",
                      "params": ["name": "ask_user", "arguments": ["question": "Tabs or spaces?"]]])
        let text = Self.text(harness.output.waitFor(id: 22))
        #expect(text?.hasPrefix("No answer: The user skipped the question.") == true)
    }

    @Test func questionWithoutWordsIsRefusedAndNeverShown() throws {
        let asked = Box<BridgeQuestion>()
        let harness = try makeHarness { _ in .allow }
        defer { harness.broker.stop() }
        harness.broker.onQuestion = { question, _ in asked.value = question }
        harness.send(["jsonrpc": "2.0", "id": 23, "method": "tools/call",
                      "params": ["name": "ask_user", "arguments": ["question": "  "]]])
        let reply = harness.output.waitFor(id: 23)
        #expect((reply?["result"] as? [String: Any])?["isError"] as? Bool == true)
        #expect(asked.value == nil)
    }

    @Test func questionIsUnansweredWhenNOTCHYIsNotRunningOrGoesAway() throws {
        let (input, lines, done) = startHelper(socket: socketPath(), token: "t") // No broker listening.
        var data = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 24, "method": "tools/call",
                                                                "params": ["name": "ask_user", "arguments": ["question": "Ship it?"]]])
        data.append(UInt8(ascii: "\n"))
        input.fileHandleForWriting.write(data)
        #expect(Self.text(lines.waitFor(id: 24))?.hasPrefix("No answer: Perch isn't running") == true)
        input.fileHandleForWriting.closeFile()
        #expect(done.wait(timeout: .now() + 5) == .success)

        let harness = try makeHarness { _ in .allow }
        harness.broker.onQuestion = { _, _ in } // Never answers.
        harness.send(["jsonrpc": "2.0", "id": 25, "method": "tools/call",
                      "params": ["name": "ask_user", "arguments": ["question": "Ship it?"]]])
        Thread.sleep(forTimeInterval: 0.3)
        harness.broker.stop()
        #expect(Self.text(harness.output.waitFor(id: 25))?.hasPrefix("No answer: Perch quit") == true)
    }

    @Test func helperDisconnectAndWithdrawalAreReported() throws {
        let path = socketPath()
        let broker = ApprovalBroker(socketPath: path)
        let withdrawn = Box<String>(), disconnected = Box<String>()
        broker.onRequest = { _, _ in }
        broker.onWithdraw = { _, requestID in withdrawn.value = requestID }
        broker.onDisconnect = { token in disconnected.value = token }
        try broker.start()
        defer { broker.stop() }
        let (input, _, done) = startHelper(socket: path, token: "tok-9")
        func send(_ message: [String: Any]) {
            var data = try! JSONSerialization.data(withJSONObject: message)
            data.append(UInt8(ascii: "\n"))
            input.fileHandleForWriting.write(data)
        }
        send(["jsonrpc": "2.0", "id": 11, "method": "tools/call", "params": ["arguments": ["tool_name": "Bash", "input": ["command": "ls"]]]])
        send(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 11]])
        input.fileHandleForWriting.closeFile()
        #expect(done.wait(timeout: .now() + 5) == .success)
        let deadline = Date().addingTimeInterval(5)
        while disconnected.value == nil, Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
        #expect(withdrawn.value == "11")
        #expect(disconnected.value == "tok-9")
    }

    @Test func socketIsOwnerOnlyAndConfigNamesTheHelper() throws {
        let path = socketPath()
        let broker = ApprovalBroker(socketPath: path)
        try broker.start()
        defer { broker.stop() }
        let permissions = try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
        let config = ApprovalBridgeHelper.mcpConfig(helperExecutable: "/Applications/Notchy.app/Contents/MacOS/Notchy",
                                                    socketPath: path, token: "secret")
        #expect(config.contains("--notchy-approval-bridge"))
        #expect(config.contains("NOTCHY_APPROVAL_TOKEN"))
        #expect(ApprovalBridgeHelper.qualifiedToolName == "mcp__notchy__approve")
        // Written to an owner-only file, so the token stays off every command line.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nt-cfg-\(UUID().uuidString.prefix(6))")
        let file = try ApprovalBridgeHelper.writeMCPConfig(helperExecutable: "/x/Notchy", socketPath: path, token: "secret",
                                                           folder: folder, name: "session")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
        #expect(try FileManager.default.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int == 0o700)
        #expect(try String(contentsOf: file, encoding: .utf8).contains("secret"))
    }
}

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: T?
    var value: T? {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
