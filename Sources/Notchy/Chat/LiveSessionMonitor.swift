import CoreServices
import Foundation
import Observation
import NotchyCore

/// Follows every Claude Code and Codex session on this Mac, wherever it was started (a terminal,
/// VS Code, the agents' own apps), by watching the logs the agents write as they work.
///
/// File-system events say which log changed; only the end of that log is read again. Nothing is
/// sent anywhere and nothing is written: it reads the agents' own files, on this Mac.
@MainActor
@Observable
final class LiveSessionMonitor {
    /// Sessions working now, then ones that finished in the last few minutes; newest first.
    private(set) var sessions: [LiveSession] = []

    /// Sessions NOTCHY runs itself, which the notch already shows as its own.
    @ObservationIgnored var ownSessionIDs: () -> Set<String> = { [] }
    /// A session started working, or finished (`false`).
    @ObservationIgnored var onSessionChange: ((LiveSession, _ started: Bool) -> Void)?
    /// Wraps updates, so the closed notch can animate as sessions come and go.
    @ObservationIgnored var applyChange: ((() -> Void) -> Void)?

    /// How long a finished session stays listed.
    nonisolated static let keepFinished: TimeInterval = 10 * 60

    @ObservationIgnored private var roots: [String: String] = [:] // agent id → folder of its session logs
    @ObservationIgnored private var byPath: [String: LiveSession] = [:]
    @ObservationIgnored private var stream: FSEventStreamRef?
    @ObservationIgnored private var pending: Set<String> = []
    @ObservationIgnored private var reading = false
    @ObservationIgnored private var timer: Timer?

    var working: [LiveSession] { sessions.filter { $0.isLive() } }

    func session(id: String) -> LiveSession? { sessions.first { $0.id == id } }

    /// Starts watching the given agents' logs (agent id → data folder), or switches to a new set.
    func watch(_ agents: [String: String]) {
        var roots: [String: String] = [:]
        for (id, dataDirectory) in agents {
            switch id {
            case "claude-code": roots[id] = (dataDirectory as NSString).appendingPathComponent("projects")
            case "codex": roots[id] = (dataDirectory as NSString).appendingPathComponent("sessions")
            default: continue
            }
        }
        roots = roots.mapValues { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
        guard roots != self.roots else { return }
        stop()
        self.roots = roots
        guard !roots.isEmpty else { return }
        startStream()
        scanRecent()
        // Quiet logs send no events: re-check now and then so stalled sessions age out.
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.publish() }
        }
    }

    func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
        }
        stream = nil
        timer?.invalidate()
        timer = nil
        roots = [:]
        byPath = [:]
        pending = []
        if !sessions.isEmpty { update { sessions = [] } }
    }

    // MARK: - Reading

    /// Logs touched in the last little while: sessions that may still be running.
    private func scanRecent() {
        let roots = roots
        Task {
            let recent = await Task.detached(priority: .utility) { () -> [String] in
                let cutoff = Date.now.addingTimeInterval(-Self.keepFinished)
                return roots.flatMap { agentID, root in
                    AgentSessionLog.sessionFiles(agentID: agentID, dataDirectory: (root as NSString).deletingLastPathComponent)
                        .prefix { $0.modified > cutoff }
                        .map(\.path)
                }
            }.value
            changed(recent)
        }
    }

    private func changed(_ paths: [String]) {
        pending.formUnion(paths.filter(isSessionLog))
        readPending()
    }

    /// Reads the changed logs off the main thread, one batch at a time.
    private func readPending() {
        guard !reading, !pending.isEmpty else { return }
        reading = true
        let batch = pending
        pending = []
        let agents = batch.reduce(into: [String: String]()) { result, path in result[path] = agentID(of: path) }
        Task {
            let read = await Task.detached(priority: .utility) { () -> [String: LiveSession?] in
                var read: [String: LiveSession?] = [:]
                for (path, agentID) in agents {
                    let modified = (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .now
                    read[path] = LiveSessionLog.read(agentID: agentID, path: path, modified: modified)
                }
                return read
            }.value
            var settling = !read.isEmpty
            for (path, session) in read {
                let before = byPath[path]
                byPath[path] = session
                guard let session, !ownSessionIDs().contains(session.id) else { continue }
                // Between two tools the agent is briefly "thinking"; the next tool usually follows
                // within a second. Hold that in-between state back a moment so the notch doesn't
                // flick to Thinking and back on every step.
                let between = session.isWorking && session.turn.currentStep == nil
                    && before?.turn.currentStep != nil && before?.turn.id == session.turn.id
                if !between { settling = false }
                let wasLive = before?.isLive() ?? false
                if session.isLive(), !wasLive || before?.turn.id != session.turn.id {
                    onSessionChange?(session, true)
                } else if wasLive, !session.isWorking {
                    onSessionChange?(session, false)
                }
            }
            if settling {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(1.2))
                    self?.publish()
                }
            } else {
                publish()
            }
            reading = false
            readPending()
        }
    }

    /// Recomputes the list: live sessions, then recently finished ones.
    private func publish() {
        let now = Date.now
        let own = ownSessionIDs()
        let cutoff = now.addingTimeInterval(-Self.keepFinished)
        byPath = byPath.filter { $0.value.isLive(at: now) || $0.value.lastEvent > cutoff }
        let list = byPath.values
            .filter { !own.contains($0.id) }
            .sorted { lhs, rhs in
                let (l, r) = (lhs.isLive(at: now), rhs.isLive(at: now))
                return l != r ? l : lhs.lastEvent > rhs.lastEvent
            }
        guard list != sessions else { return }
        update { sessions = Array(list.prefix(20)) }
    }

    private func update(_ change: () -> Void) {
        if let applyChange { applyChange(change) } else { change() }
    }

    private func agentID(of path: String) -> String? {
        roots.first { path.hasPrefix($0.value + "/") }?.key
    }

    /// A session's own log: Claude Code's sit one folder down (deeper ones are subagents');
    /// Codex's are named `rollout-…`.
    private func isSessionLog(_ path: String) -> Bool {
        guard path.hasSuffix(".jsonl"), let agentID = agentID(of: path), let root = roots[agentID] else { return false }
        switch agentID {
        case "claude-code":
            return (path.dropFirst(root.count + 1)).split(separator: "/").count == 2
        case "codex":
            return (path as NSString).lastPathComponent.hasPrefix("rollout-")
        default:
            return false
        }
    }

    // MARK: - File-system events

    private func startStream() {
        let folders = Array(roots.values).filter { FileManager.default.fileExists(atPath: $0) }
        guard !folders.isEmpty else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let list = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            let monitor = Unmanaged<LiveSessionMonitor>.fromOpaque(info).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.changed(Array(list.prefix(count))) }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
                                             | kFSEventStreamCreateFlagNoDefer)
        guard let stream = FSEventStreamCreate(nil, callback, &context, folders as CFArray,
                                               FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) else { return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
        self.stream = stream
    }
}
