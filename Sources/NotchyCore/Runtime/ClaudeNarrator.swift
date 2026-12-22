import Foundation

/// The narrator's model: a small Claude, kept running for the length of a call through the user's
/// own Claude Code sign-in. It is asked one thing at a time and answers in a sentence or two.
///
/// It runs with no tools, loads no settings, hooks, MCP servers or project files, works in an
/// empty folder and saves no session, so it can do nothing but write, and leaves no trace in the
/// user's history.
@MainActor
public final class ClaudeNarrator {
    private let executable: String
    private let environment: [String: String]
    private let model: String
    private var process: ManagedProcess?
    /// Questions sent and not yet answered, oldest first. One that timed out stays, with nobody
    /// waiting, so its late answer isn't taken for the next one's.
    private var waiting: [(id: Int, answer: ((String?) -> Void)?)] = []
    private var nextID = 0
    /// It stopped before answering anything (a Claude Code without these options, or not signed
    /// in): it isn't started again.
    private var answeredOnce = false, unusable = false

    public init(executable: String, environment: [String: String], model: String = "haiku") {
        self.executable = executable
        self.environment = environment
        self.model = model
    }

    /// The command line: print mode, taking prompts as a stream, and stripped of everything but the model.
    public static func arguments(model: String) -> [String] {
        ["-p", "--model", model, "--output-format", "stream-json", "--verbose", "--input-format", "stream-json",
         "--system-prompt", NarratorPrompts.system, "--tools", "", "--no-session-persistence",
         "--strict-mcp-config", "--disable-slash-commands", "--setting-sources", ""]
    }

    /// Starts the process ahead of the first question, so that one doesn't wait for it.
    public func warmUp() {
        if process == nil, !unusable { try? start() }
    }

    /// Asks one thing. `nil` if it can't be asked, fails, or takes longer than `timeout`: the
    /// caller always has something plainer to say instead.
    public func ask(_ prompt: String, timeout: Duration = .seconds(6)) async -> String? {
        if process == nil, !unusable { try? start() }
        guard let process else { return nil }
        nextID += 1
        let id = nextID
        return await withCheckedContinuation { continuation in
            waiting.append((id, { continuation.resume(returning: $0) }))
            process.writeLine(ClaudeProviderSession.message(prompt))
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: timeout)
                self?.giveUp(on: id)
            }
        }
    }

    public func close() {
        process?.terminate()
        process = nil
        answerAll(nil)
    }

    private func start() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("perch-narrator", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let process = ManagedProcess(executable: executable, arguments: Self.arguments(model: model),
                                     workingDirectory: folder.path, environment: environment)
        try process.start(
            onLine: { [weak self, weak process] line in
                MainActor.assumeIsolated {
                    guard let self, let process, self.process === process else { return }
                    self.read(line)
                }
            },
            onExit: { [weak self, weak process] _ in
                MainActor.assumeIsolated {
                    guard let self, self.process === process else { return }
                    self.process = nil
                    if !self.answeredOnce { self.unusable = true }
                    self.answerAll(nil)
                }
            })
        self.process = process
    }

    /// Each question ends in one `result` line, in the order they were asked.
    private func read(_ line: String) {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["type"] as? String == "result", !waiting.isEmpty else { return }
        let failed = object["is_error"] as? Bool == true || (object["subtype"] as? String ?? "success") != "success"
        let text = (object["result"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !failed { answeredOnce = true }
        waiting.removeFirst().answer?(failed || text?.isEmpty != false ? nil : text)
    }

    private func giveUp(on id: Int) {
        guard let index = waiting.firstIndex(where: { $0.id == id }), let answer = waiting[index].answer else { return }
        waiting[index].answer = nil
        answer(nil)
    }

    private func answerAll(_ text: String?) {
        let all = waiting
        waiting.removeAll()
        all.forEach { $0.answer?(text) }
    }
}
