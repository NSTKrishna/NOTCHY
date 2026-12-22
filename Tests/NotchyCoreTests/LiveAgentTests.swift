import Foundation
import Testing
@testable import NotchyCore

// End-to-end tests against the real Claude Code and Codex CLIs, with real approvals. They spend a
// little of the account's usage, so they only run when asked:
//
//   NOTCHY_LIVE_AGENT_TESTS=1 NOTCHY_HELPER=$PWD/.build/debug/Notchy scripts/test.sh --filter LiveAgentTests

private let environment = ProcessInfo.processInfo.environment
private let enabled = environment["NOTCHY_LIVE_AGENT_TESTS"] == "1"

private func tool(_ name: String) -> String {
    environment["NOTCHY_\(name.uppercased())"] ?? (NSHomeDirectory() + "/.local/bin/" + name)
}

private func workFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("notchy-live-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

@MainActor
private final class Collected {
    var events: [AgentChatEvent] = []
    func wait(seconds: Double, until done: ([AgentChatEvent]) -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if done(events) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return done(events)
    }
}

private func ended(_ events: [AgentChatEvent]) -> Bool {
    events.contains { event in
        switch event {
        case .finished, .failed, .usageLimitReached, .cancelled: true
        default: false
        }
    }
}

private let prompt = "Create a file named approved.txt containing exactly the word hi. Use a file-writing tool. Then reply done."

@Suite(.serialized, .enabled(if: enabled))
@MainActor
struct LiveAgentTests {
    @Test(arguments: [true, false])
    func claudeApprovalDecidesWhetherTheFileIsWritten(allow: Bool) async throws {
        let folder = try workFolder()
        let socket = (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-live-\(UUID().uuidString.prefix(6)).sock")
        let broker = ApprovalBroker(socketPath: socket)
        let asked = Box<String>()
        broker.onRequest = { request, reply in
            asked.value = request.toolName
            reply(allow ? .allow : .deny("Denied by the live test"))
        }
        try broker.start()
        defer { broker.stop() }

        let helper = try #require(environment["NOTCHY_HELPER"], "Set NOTCHY_HELPER to the built Notchy binary")
        let route = ClaudeApprovalRoute(mcpConfig: ApprovalBridgeHelper.mcpConfig(helperExecutable: helper, socketPath: socket, token: "live"),
                                        toolName: ApprovalBridgeHelper.qualifiedToolName, respond: { _, _ in })
        let capabilities = ProviderCapabilities(approvals: true, resume: true, modelSelection: true, effortSelection: true,
                                                streamingText: true, appServer: false)
        let session = ClaudeProviderSession(
            launch: SessionLaunch(sessionKey: "live", executable: tool("claude"), workingDirectory: folder.path,
                                  environment: environment, resumeID: nil),
            capabilities: capabilities, approvals: route)
        let log = Collected()
        session.onEvent = { log.events.append($0) }
        try session.send(prompt, options: TurnOptions())

        #expect(await log.wait(seconds: 150, until: ended))
        #expect(asked.value != nil, "Claude never asked for permission")
        let written = FileManager.default.fileExists(atPath: folder.appendingPathComponent("approved.txt").path)
        #expect(written == allow)
    }

    /// One Claude process takes several turns: it remembers the first, still asks for approval in a
    /// later one, and a stopped turn leaves it running.
    @Test func claudeKeptProcessRemembersAsksAndSurvivesAStop() async throws {
        let folder = try workFolder()
        let socket = (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-live-\(UUID().uuidString.prefix(6)).sock")
        let broker = ApprovalBroker(socketPath: socket)
        let asked = Box<String>()
        broker.onRequest = { request, reply in
            asked.value = request.toolName
            reply(.allow)
        }
        try broker.start()
        defer { broker.stop() }

        let helper = try #require(environment["NOTCHY_HELPER"], "Set NOTCHY_HELPER to the built Notchy binary")
        let route = ClaudeApprovalRoute(mcpConfig: ApprovalBridgeHelper.mcpConfig(helperExecutable: helper, socketPath: socket, token: "live"),
                                        toolName: ApprovalBridgeHelper.qualifiedToolName, respond: { _, _ in })
        let capabilities = ProviderCapabilities(approvals: true, resume: true, modelSelection: true, effortSelection: true,
                                                streamingText: true, appServer: false, keepsRunning: true)
        let session = ClaudeProviderSession(
            launch: SessionLaunch(sessionKey: "live", executable: tool("claude"), workingDirectory: folder.path,
                                  environment: environment, resumeID: nil),
            capabilities: capabilities, approvals: route)
        defer { session.close() }
        let log = Collected()
        session.onEvent = { log.events.append($0) }
        func turn(_ prompt: String, stopAfter: Double? = nil) async throws -> (events: [AgentChatEvent], firstText: Double?) {
            log.events = []
            let start = Date()
            var firstText: Double?
            try session.send(prompt, options: TurnOptions())
            if let stopAfter {
                try? await Task.sleep(for: .seconds(stopAfter))
                session.cancel()
            }
            _ = await log.wait(seconds: 150) { events in
                if firstText == nil, events.contains(where: { if case .textDelta = $0 { true } else { false } }) {
                    firstText = Date().timeIntervalSince(start)
                }
                return ended(events)
            }
            return (log.events, firstText)
        }

        let first = try await turn("The word of the day is marmalade. Reply with exactly: noted")
        #expect(first.events.contains { if case .finished = $0 { true } else { false } })
        let stopped = try await turn("Write a 600 word essay about rivers.", stopAfter: 2)
        #expect(stopped.events.last == .cancelled)
        let second = try await turn("Create a file named approved.txt containing the word of the day. Use a file-writing tool. Then reply done.")
        #expect(second.events.contains { if case .finished = $0 { true } else { false } })
        #expect(asked.value != nil, "Claude never asked for permission")
        let written = try? String(contentsOf: folder.appendingPathComponent("approved.txt"), encoding: .utf8)
        #expect(written?.lowercased().contains("marmalade") == true)
        print("first text after: cold \(first.firstText ?? -1) s, kept \(second.firstText ?? -1) s")
    }

    /// Claude Code calls Perch's `ask_user` without a permission prompt, and uses the answer.
    @Test func claudeAsksThroughPerchAndUsesTheAnswer() async throws {
        let folder = try workFolder()
        let socket = (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-live-\(UUID().uuidString.prefix(6)).sock")
        let broker = ApprovalBroker(socketPath: socket)
        let asked = Box<BridgeQuestion>(), permissions = Box<[String]>()
        permissions.value = []
        broker.onRequest = { request, reply in
            permissions.value = (permissions.value ?? []) + [request.toolName]
            reply(.deny("Denied by the live test"))
        }
        broker.onQuestion = { question, reply in
            asked.value = question
            reply(.answer("heliotrope"))
        }
        try broker.start()
        defer { broker.stop() }

        let helper = try #require(environment["NOTCHY_HELPER"], "Set NOTCHY_HELPER to the built Notchy binary")
        let route = ClaudeApprovalRoute(mcpConfig: ApprovalBridgeHelper.mcpConfig(helperExecutable: helper, socketPath: socket, token: "live"),
                                        toolName: ApprovalBridgeHelper.qualifiedToolName,
                                        questionToolName: ApprovalBridgeHelper.qualifiedQuestionToolName, respond: { _, _ in })
        let capabilities = ProviderCapabilities(approvals: true, resume: true, modelSelection: true, effortSelection: true,
                                                streamingText: true, appServer: false)
        let session = ClaudeProviderSession(
            launch: SessionLaunch(sessionKey: "live-ask", executable: tool("claude"), workingDirectory: folder.path,
                                  environment: environment, resumeID: nil),
            capabilities: capabilities, approvals: route)
        let log = Collected()
        session.onEvent = { log.events.append($0) }
        try session.send("I'm thinking of a colour. Ask me which one, offering three options, then reply with only the colour I named.",
                         options: TurnOptions())

        #expect(await log.wait(seconds: 150, until: ended))
        #expect(asked.value != nil, "Claude never called ask_user")
        #expect(permissions.value == [], "ask_user should need no permission prompt")
        let reply = log.events.reduce(into: "") { text, event in
            if case let .textDelta(delta) = event { text += delta }
            if case let .finished(result?) = event, text.isEmpty { text = result }
        }
        #expect(reply.lowercased().contains("heliotrope"))
        #expect(log.events.contains { if case .stepStarted(_, "Asking you a question", _, _) = $0 { true } else { false } })
    }

    /// The real Codex starts Perch's helper from the config override, hands it the session token,
    /// and a call to `ask_user` reaches the broker and comes back with the answer. Codex's own
    /// `mcpServer/tool/call` makes the call, so this needs no model and no sign-in.
    @Test func codexStartsTheHelperAndCarriesAQuestionThroughIt() async throws {
        let socket = (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-live-\(UUID().uuidString.prefix(6)).sock")
        let broker = ApprovalBroker(socketPath: socket)
        let asked = Box<BridgeQuestion>()
        broker.onQuestion = { question, reply in
            asked.value = question
            reply(.answer("heliotrope"))
        }
        try broker.start()
        defer { broker.stop() }

        let helper = try #require(environment["NOTCHY_HELPER"], "Set NOTCHY_HELPER to the built Notchy binary")
        let folder = try workFolder()
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: tool("codex"))
        process.arguments = ["app-server", "-c", ApprovalBridgeHelper.codexConfigOverride(helperExecutable: helper, socketPath: socket)]
        process.environment = environment.merging([ApprovalBridgeHelper.tokenVariable: "live-codex"]) { _, new in new }
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }
        func send(_ message: [String: Any]) {
            var data = try! JSONSerialization.data(withJSONObject: message)
            data.append(UInt8(ascii: "\n"))
            input.fileHandleForWriting.write(data)
        }
        let replies = Box<[Int: [String: Any]]>()
        replies.value = [:]
        let buffer = Box<Data>()
        buffer.value = Data()
        output.fileHandleForReading.readabilityHandler = { handle in
            var data = (buffer.value ?? Data()) + handle.availableData
            while let newline = data.firstIndex(of: UInt8(ascii: "\n")) {
                let line = data[data.startIndex..<newline]
                data.removeSubrange(data.startIndex...newline)
                if let message = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                   message["method"] == nil, let id = message["id"] as? Int {
                    replies.value = (replies.value ?? [:]).merging([id: message]) { _, new in new }
                }
            }
            buffer.value = data
        }
        func reply(_ id: Int, seconds: Double = 60) async -> [String: Any]? {
            let deadline = Date().addingTimeInterval(seconds)
            while Date() < deadline {
                if let found = replies.value?[id] { return found }
                try? await Task.sleep(for: .milliseconds(50))
            }
            return nil
        }

        send(["id": 1, "method": "initialize", "params": CodexAppServerMapper.initializeParams(version: "0.1")])
        #expect(await reply(1) != nil)
        send(["method": "initialized", "params": [String: Any]()])
        send(["id": 2, "method": "thread/start", "params": CodexAppServerMapper.threadStartParams(
            cwd: folder.path, model: nil, instructions: AskUserTool.instructions(toolName: ApprovalBridgeHelper.qualifiedQuestionToolName))])
        let thread = ((await reply(2))?["result"] as? [String: Any])?["thread"] as? [String: Any]
        let threadID = try #require(thread?["id"] as? String, "Codex didn't start a thread with the helper configured")
        send(["id": 3, "method": "mcpServer/tool/call", "params": [
            "threadId": threadID, "server": ApprovalBridgeHelper.serverName, "tool": AskUserTool.name,
            "arguments": ["question": "Which colour?", "options": ["heliotrope", "teal"]]]])
        let content = (((await reply(3))?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first
        #expect(content?["text"] as? String == "heliotrope")
        #expect(asked.value == BridgeQuestion(token: "live-codex", requestID: asked.value?.requestID ?? "", question: "Which colour?",
                                              options: ["heliotrope", "teal"]))
    }

    /// The real Gemini CLI, through ACP, with Perch's helper: it asks through `ask_user` and uses
    /// the answer. Needs an account Gemini CLI still serves.
    @Test func geminiAsksThroughPerchAndUsesTheAnswer() async throws {
        let folder = try workFolder()
        let socket = (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-live-\(UUID().uuidString.prefix(6)).sock")
        let broker = ApprovalBroker(socketPath: socket)
        let asked = Box<BridgeQuestion>()
        broker.onQuestion = { question, reply in
            asked.value = question
            reply(.answer("heliotrope"))
        }
        try broker.start()
        defer { broker.stop() }

        let helper = try #require(environment["NOTCHY_HELPER"], "Set NOTCHY_HELPER to the built Notchy binary")
        let session = ACPSession(
            provider: .gemini,
            launch: SessionLaunch(sessionKey: "live-gemini", executable: tool("gemini"), workingDirectory: folder.path,
                                  environment: environment, resumeID: nil),
            capabilities: .baseline(for: .gemini),
            helper: HelperRoute(command: helper, arguments: [ApprovalBridgeHelper.launchFlag, socket],
                                environment: [ApprovalBridgeHelper.tokenVariable: "live-gemini"]))
        let log = Collected()
        var approvals: [String] = []
        session.onEvent = { event in
            log.events.append(event)
            if case let .approvalRequested(request) = event {
                approvals.append(request.title)
                session.respond(to: request, with: .deny(reason: "Denied by the live test"))
            }
        }
        try session.send("I'm thinking of a colour. Ask me which one, offering three options, then reply with only the colour I named.",
                         options: TurnOptions())

        #expect(await log.wait(seconds: 180, until: ended))
        session.close()
        for case let .failed(message) in log.events {
            Issue.record("Gemini couldn't run a turn, so its use of ask_user is unverified: \(message)")
            return
        }
        #expect(asked.value != nil, "Gemini never called ask_user")
        #expect(approvals == [], "ask_user should need no approval")
        let reply = log.events.reduce(into: "") { text, event in
            if case let .textDelta(delta) = event { text += delta }
        }
        #expect(reply.lowercased().contains("heliotrope"))
    }

    /// Codex decides by itself to ask through Perch, and uses the answer. Needs a signed-in account.
    @Test func codexAsksThroughPerchAndUsesTheAnswer() async throws {
        let folder = try workFolder()
        let socket = (NSTemporaryDirectory() as NSString).appendingPathComponent("nt-live-\(UUID().uuidString.prefix(6)).sock")
        let broker = ApprovalBroker(socketPath: socket)
        let asked = Box<BridgeQuestion>()
        broker.onQuestion = { question, reply in
            asked.value = question
            reply(.answer("heliotrope"))
        }
        try broker.start()
        defer { broker.stop() }

        let helper = try #require(environment["NOTCHY_HELPER"], "Set NOTCHY_HELPER to the built Notchy binary")
        let route = CodexQuestionRoute(
            configOverride: ApprovalBridgeHelper.codexConfigOverride(helperExecutable: helper, socketPath: socket),
            environment: [ApprovalBridgeHelper.tokenVariable: "live-codex-ask"], toolName: ApprovalBridgeHelper.qualifiedQuestionToolName)
        let capabilities = ProviderCapabilities(approvals: true, resume: true, modelSelection: true, effortSelection: true,
                                                streamingText: true, appServer: true)
        let session = CodexAppServerSession(
            launch: SessionLaunch(sessionKey: "live-codex-ask", executable: tool("codex"), workingDirectory: folder.path,
                                  environment: environment, resumeID: nil),
            capabilities: capabilities, questions: route)
        let log = Collected()
        var approvals = 0
        session.onEvent = { event in
            log.events.append(event)
            if case let .approvalRequested(request) = event {
                approvals += 1
                session.respond(to: request, with: .deny(reason: "Denied by the live test"))
            }
        }
        try session.send("I'm thinking of a colour. Ask me which one, offering three options, then reply with only the colour I named.",
                         options: TurnOptions())

        #expect(await log.wait(seconds: 180, until: ended))
        session.close()
        for case let .failed(message) in log.events {
            Issue.record("Codex couldn't run a turn, so its use of ask_user is unverified: \(message)")
            return
        }
        if log.events.contains(where: { if case .usageLimitReached = $0 { true } else { false } }) {
            Issue.record("Codex account is at its usage limit; the live test couldn't run a turn.")
            return
        }
        #expect(asked.value != nil, "Codex never called ask_user")
        #expect(approvals == 0, "ask_user should need no approval")
        let reply = log.events.reduce(into: "") { text, event in
            if case let .textDelta(delta) = event { text += delta }
        }
        #expect(reply.lowercased().contains("heliotrope"))
    }

    @Test(arguments: [true, false])
    func codexApprovalDecidesWhetherTheFileIsWritten(allow: Bool) async throws {
        let folder = try workFolder()
        let capabilities = ProviderCapabilities(approvals: true, resume: true, modelSelection: true, effortSelection: true,
                                                streamingText: true, appServer: true)
        let session = CodexAppServerSession(
            launch: SessionLaunch(sessionKey: "live-codex", executable: tool("codex"), workingDirectory: folder.path,
                                  environment: environment, resumeID: nil),
            capabilities: capabilities)
        let log = Collected()
        var askedCount = 0
        session.onEvent = { event in
            log.events.append(event)
            if case let .approvalRequested(request) = event {
                askedCount += 1
                session.respond(to: request, with: allow ? .allow : .deny(reason: "Denied by the live test"))
            }
        }
        try session.send(prompt, options: TurnOptions())

        #expect(await log.wait(seconds: 180, until: ended))
        session.close()
        if log.events.contains(where: { if case .usageLimitReached = $0 { true } else { false } }) {
            Issue.record("Codex account is at its usage limit; the live test couldn't run a turn.")
            return
        }
        #expect(askedCount > 0, "Codex never asked for permission")
        let written = FileManager.default.fileExists(atPath: folder.appendingPathComponent("approved.txt").path)
        #expect(written == allow)
    }
}
