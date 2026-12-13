import Foundation
import Testing
@testable import NotchyCore

// Integration tests: these start real processes.

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _lines: [String] = []
    private var _exit: ManagedProcess.Exit?
    let exited = DispatchSemaphore(value: 0)

    var lines: [String] { lock.withLock { _lines } }
    var exit: ManagedProcess.Exit? { lock.withLock { _exit } }
    func line(_ text: String) { lock.withLock { _lines.append(text) } }
    func finish(_ exit: ManagedProcess.Exit) {
        lock.withLock { _exit = exit }
        exited.signal()
    }
}

private let callbacks = DispatchQueue(label: "test.callbacks")

private func run(_ script: String, registry: ProcessRegistry = ProcessRegistry(),
                 configure: (ManagedProcess) -> Void = { _ in }) throws -> Recorder {
    let recorder = Recorder()
    let process = ManagedProcess(executable: "/bin/sh", arguments: ["-c", script], workingDirectory: "/tmp",
                                 environment: ["PATH": "/usr/bin:/bin"], callbackQueue: callbacks, registry: registry)
    try process.start(onLine: recorder.line, onExit: recorder.finish)
    configure(process)
    return recorder
}

/// One at a time: the registry test stops every agent process, which would cut the others short.
@Suite(.serialized)
struct ManagedProcessTests {
    @Test func linesArriveInOrderAndTheExitComesLast() throws {
        let recorder = try run("echo one; echo two; printf 'three'; echo oops >&2; exit 3")
        #expect(recorder.exited.wait(timeout: .now() + 10) == .success)
        #expect(recorder.lines == ["one", "two", "three"])
        #expect(recorder.exit?.status == 3)
        #expect(recorder.exit?.errorOutput.contains("oops") == true)
        #expect(recorder.exit?.wasTerminated == false)
    }

    @Test func stdinStaysOpenForAConversation() throws {
        var handle: ManagedProcess?
        let recorder = try run("while read line; do echo \"got $line\"; done") { handle = $0 }
        handle?.writeLine("hello")
        handle?.writeLine("again")
        handle?.closeInput()
        #expect(recorder.exited.wait(timeout: .now() + 10) == .success)
        #expect(recorder.lines == ["got hello", "got again"])
        #expect(recorder.exit?.status == 0)
    }

    @Test func terminateStopsALongRunningProcess() throws {
        var handle: ManagedProcess?
        let started = Date()
        let recorder = try run("sleep 30") { handle = $0 }
        handle?.terminate(grace: 1)
        #expect(recorder.exited.wait(timeout: .now() + 10) == .success)
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(recorder.exit?.wasTerminated == true)
    }

    @Test func processThatIgnoresSIGTERMIsKilledAfterTheGracePeriod() throws {
        var handle: ManagedProcess?
        let recorder = try run("trap '' TERM; sleep 30") { handle = $0 }
        Thread.sleep(forTimeInterval: 0.2) // Let the trap install.
        handle?.terminate(grace: 0.5)
        #expect(recorder.exited.wait(timeout: .now() + 10) == .success)
        #expect(recorder.exit?.wasTerminated == true)
    }

    @Test func registryTracksRunningProcessesAndStopsThemAll() throws {
        // Its own registry, so it never touches processes from other tests.
        let registry = ProcessRegistry()
        let first = try run("sleep 30", registry: registry)
        let second = try run("sleep 30", registry: registry)
        #expect(registry.count == 2)
        registry.terminateAll(grace: 0.5)
        #expect(first.exited.wait(timeout: .now() + 10) == .success)
        #expect(second.exited.wait(timeout: .now() + 10) == .success)
        #expect(registry.count == 0)
    }

    @Test func missingExecutableThrowsInsteadOfHanging() {
        let process = ManagedProcess(executable: "/nonexistent/agent", arguments: [], workingDirectory: "/tmp",
                                     environment: [:], callbackQueue: callbacks)
        #expect(throws: (any Error).self) { try process.start(onLine: { _ in }, onExit: { _ in }) }
    }
}
