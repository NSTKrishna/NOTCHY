import Foundation
import NotchyCore

/// One run of an agent's CLI for one turn: writes the prompt to its standard input, turns each
/// line it prints into events, and reports when it exits.
///
/// Events and the exit are delivered on the main queue, in order, with the exit last.
final class AgentProcess: @unchecked Sendable {
    private let process = Process()
    private let queue = DispatchQueue(label: "dev.notchy.agent-process")
    private var parser: AgentStreamParser
    private var pending = Data()
    private var stderrTail = Data()
    private let finished = DispatchGroup()

    init(executable: String, arguments: [String], workingDirectory: String,
         searchPath: [String], backend: AgentChatBackend) {
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        var environment = ProcessInfo.processInfo.environment
        // The user's PATH, so `#!/usr/bin/env node` CLIs and the tools agents call are found.
        environment["PATH"] = searchPath.joined(separator: ":")
        environment["NO_COLOR"] = "1"
        process.environment = environment
        parser = backend.makeParser()
    }

    /// Starts the agent. `onEvent` and `onExit` run on the main queue.
    func start(prompt: String,
               onEvent: @escaping @MainActor (AgentChatEvent) -> Void,
               onExit: @escaping @MainActor (_ status: Int32, _ errorOutput: String) -> Void) throws {
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr

        finished.enter() // stdout closed
        finished.enter() // stderr closed
        finished.enter() // process exited

        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty {
                handle.readabilityHandler = nil
                self.queue.async {
                    self.consume(Data(), flush: true, onEvent: onEvent)
                    self.finished.leave()
                }
            } else {
                self.queue.async { self.consume(data, flush: false, onEvent: onEvent) }
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { return }
            if data.isEmpty {
                handle.readabilityHandler = nil
                self.queue.async { self.finished.leave() }
            } else {
                self.queue.async {
                    self.stderrTail.append(data)
                    if self.stderrTail.count > 8192 { self.stderrTail = self.stderrTail.suffix(4096) }
                }
            }
        }
        process.terminationHandler = { [weak self] _ in self?.finished.leave() }

        try process.run()

        let input = stdin.fileHandleForWriting
        input.write(Data(prompt.utf8))
        try? input.close()

        finished.notify(queue: queue) { [weak self] in
            guard let self else { return }
            let status = self.process.terminationStatus
            let errors = String(decoding: self.stderrTail, as: UTF8.self)
            DispatchQueue.main.async { MainActor.assumeIsolated { onExit(status, errors) } }
        }
    }

    /// Asks the agent to stop, and makes sure it does.
    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        queue.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.process.isRunning == true { kill(pid, SIGKILL) }
        }
    }

    // Runs on `queue`.
    private func consume(_ data: Data, flush: Bool, onEvent: @escaping @MainActor (AgentChatEvent) -> Void) {
        pending.append(data)
        var lines: [String] = []
        while let newline = pending.firstIndex(of: UInt8(ascii: "\n")) {
            lines.append(String(decoding: pending[pending.startIndex..<newline], as: UTF8.self))
            pending.removeSubrange(pending.startIndex...newline)
        }
        if flush, !pending.isEmpty {
            lines.append(String(decoding: pending, as: UTF8.self))
            pending.removeAll()
        }
        let events = lines.flatMap { parser.parse(line: $0) }
        guard !events.isEmpty else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { events.forEach(onEvent) }
        }
    }
}
