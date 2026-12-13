import Darwin
import Foundation

/// One agent CLI process: stdin stays open for protocols that need it (Codex app-server), stdout
/// arrives line by line, the tail of stderr is kept for error messages, and the exit is reported
/// after the last line. Everything is event-driven (`readabilityHandler`); nothing polls.
///
/// Callbacks run on `callbackQueue`, in order: every line, then the exit.
public final class ManagedProcess: @unchecked Sendable {
    public struct Exit: Sendable, Equatable {
        public let status: Int32
        /// The end of what the process wrote to stderr.
        public let errorOutput: String
        /// NOTCHY ended it (cancel or quit) rather than it exiting on its own.
        public let wasTerminated: Bool
    }

    private let process = Process()
    private let queue = DispatchQueue(label: "dev.notchy.managed-process")
    private let callbackQueue: DispatchQueue
    private var stdinHandle: FileHandle?
    private var pending = Data()
    private var stderrTail = Data()
    private var terminatedByUs = false
    private let finished = DispatchGroup()
    // Touched only on `queue`.
    private var stdoutClosed = false
    private var stderrClosed = false
    private var stdoutReader: FileHandle?
    private var stderrReader: FileHandle?
    private var lineHandler: (@Sendable (String) -> Void)?

    private let registry: ProcessRegistry

    public init(executable: String, arguments: [String], workingDirectory: String,
                environment: [String: String], callbackQueue: DispatchQueue = .main,
                registry: ProcessRegistry = .shared) {
        self.registry = registry
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = URL(fileURLWithPath: workingDirectory, isDirectory: true)
        process.environment = environment
        self.callbackQueue = callbackQueue
    }

    public var isRunning: Bool { process.isRunning }
    public var processIdentifier: Int32 { process.processIdentifier }

    /// Makes writing to a pipe or socket whose reader has gone away an ordinary error instead of a
    /// signal that ends the app. Agents can exit at any moment, so this must hold process-wide.
    public static func ignoreBrokenPipes() {
        signal(SIGPIPE, SIG_IGN)
    }

    /// Starts the process. `onLine` gets each stdout line without its newline.
    public func start(onLine: @escaping @Sendable (String) -> Void,
                      onExit: @escaping @Sendable (Exit) -> Void) throws {
        Self.ignoreBrokenPipes()
        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = stderr
        stdinHandle = stdin.fileHandleForWriting

        finished.enter() // stdout closed
        finished.enter() // stderr closed
        finished.enter() // process exited

        stdoutReader = stdout.fileHandleForReading
        stderrReader = stderr.fileHandleForReading
        lineHandler = onLine
        // End of file can be reported more than once before the handler is cleared; each stream
        // leaves the group exactly once (see `closeStdout` / `closeStderr`).
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            guard let self else { return }
            self.queue.async {
                if data.isEmpty { self.closeStdout() } else { self.consume(data, flush: false) }
            }
        }
        stderr.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            guard let self else { return }
            self.queue.async {
                if data.isEmpty {
                    self.closeStderr()
                } else if !self.stderrClosed {
                    self.stderrTail.append(data)
                    if self.stderrTail.count > 8192 { self.stderrTail = self.stderrTail.suffix(4096) }
                }
            }
        }
        process.terminationHandler = { [weak self] _ in
            guard let self else { return }
            self.finished.leave()
            // A child the agent started may still hold the pipes open; don't let it delay the exit.
            self.queue.asyncAfter(deadline: .now() + 1) {
                self.closeStdout()
                self.closeStderr()
            }
        }

        do {
            try process.run()
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            throw error
        }
        registry.add(self)

        finished.notify(queue: queue) { [weak self] in
            guard let self else { return }
            self.registry.remove(self)
            let exit = Exit(status: self.process.terminationStatus,
                            errorOutput: String(decoding: self.stderrTail, as: UTF8.self),
                            wasTerminated: self.terminatedByUs)
            self.callbackQueue.async { onExit(exit) }
        }
    }

    /// Writes to the process's stdin. Ignored once the process has exited or input is closed.
    public func write(_ text: String) {
        queue.async { [weak self] in
            guard let self, let handle = self.stdinHandle, self.process.isRunning else { return }
            do { try handle.write(contentsOf: Data(text.utf8)) } catch { self.stdinHandle = nil }
        }
    }

    public func writeLine(_ text: String) { write(text + "\n") }

    /// Closes stdin, telling the process there is no more input.
    public func closeInput() {
        queue.async { [weak self] in
            try? self?.stdinHandle?.close()
            self?.stdinHandle = nil
        }
    }

    /// Asks the process and everything it started to stop (SIGTERM), and kills whatever is still
    /// running after `grace` seconds, so no command an agent ran is left behind.
    public func terminate(grace: TimeInterval = 2) {
        queue.async { [weak self] in
            guard let self, self.process.isRunning else { return }
            self.terminatedByUs = true
            try? self.stdinHandle?.close()
            self.stdinHandle = nil
            let pid = self.process.processIdentifier
            let tree = [pid] + Self.descendants(of: pid)
            tree.forEach { kill($0, SIGTERM) }
            self.queue.asyncAfter(deadline: .now() + grace) {
                // Children may have started more children in the meantime.
                let remaining = Set(tree + tree.flatMap { Self.descendants(of: $0) })
                remaining.forEach { kill($0, SIGKILL) }
            }
        }
    }

    /// Every process below `pid`, children first.
    static func descendants(of pid: pid_t) -> [pid_t] {
        var result: [pid_t] = []
        var frontier = [pid]
        while let parent = frontier.popLast() {
            var children = [pid_t](repeating: 0, count: 256)
            let bytes = proc_listchildpids(parent, &children, Int32(children.count * MemoryLayout<pid_t>.size))
            guard bytes > 0 else { continue }
            let found = children.prefix(Int(bytes) / MemoryLayout<pid_t>.size).filter { $0 > 0 }
            result += found
            frontier += found
        }
        return result
    }

    // MARK: Streams (on `queue`)

    private func closeStdout() {
        guard !stdoutClosed else { return }
        stdoutClosed = true
        stdoutReader?.readabilityHandler = nil
        consume(Data(), flush: true)
        lineHandler = nil
        finished.leave()
    }

    private func closeStderr() {
        guard !stderrClosed else { return }
        stderrClosed = true
        stderrReader?.readabilityHandler = nil
        finished.leave()
    }

    private func consume(_ data: Data, flush: Bool) {
        guard !stdoutClosed || flush, let onLine = lineHandler else { return }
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
        guard !lines.isEmpty else { return }
        let batch = lines
        callbackQueue.async { batch.forEach(onLine) }
    }
}

/// Every running agent process, so they can all be stopped when NOTCHY quits.
public final class ProcessRegistry: @unchecked Sendable {
    public static let shared = ProcessRegistry()
    public init() {}
    private let lock = NSLock()
    private var processes: [ObjectIdentifier: ManagedProcess] = [:]

    func add(_ process: ManagedProcess) { lock.withLock { processes[ObjectIdentifier(process)] = process } }
    func remove(_ process: ManagedProcess) { lock.withLock { processes[ObjectIdentifier(process)] = nil } }

    public var count: Int { lock.withLock { processes.count } }

    /// Terminates every running agent process.
    public func terminateAll(grace: TimeInterval = 2) {
        let all = lock.withLock { Array(processes.values) }
        all.forEach { $0.terminate(grace: grace) }
    }
}
