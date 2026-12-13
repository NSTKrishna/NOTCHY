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
