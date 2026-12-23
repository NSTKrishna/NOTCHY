import Foundation
import Observation
import NotchyCore

/// Each agent's past sessions, read from its own logs in the background and cached by file date,
/// for the side dock's Chats and Folders.
@MainActor
@Observable
final class SessionLibrary {
    /// Newest first, per agent id.
    private(set) var sessions: [String: [AgentSessionSummary]] = [:]
    private(set) var loading: Set<String> = []

    /// How many of the user's own newest sessions are listed. What other tools started comes on top, up
    /// to `fileLimit` files read in all, so a busy tool can't push the user's chats off the list.
    private let limit = 200
    private let fileLimit = 600
    /// Summaries already read, keyed by file path, with the file date they were read at.
    private var cache: [String: CachedSummary] = [:]

    struct CachedSummary: Sendable {
        let modified: Date
        let summary: AgentSessionSummary?
    }

    /// Some of the sessions, in the list's order, and which of them had to be read from disk.
    private struct Batch: Sendable {
        static let size = 40
        var summaries: [AgentSessionSummary] = []
        var read: [String: CachedSummary] = [:]
    }

    func sessions(for agentID: String) -> [AgentSessionSummary] { sessions[agentID] ?? [] }

    /// Re-reads an agent's session list. Only new or changed files are parsed.
    func refresh(_ agent: DetectedAgent) {
        guard let dataDirectory = agent.dataDirectory, !loading.contains(agent.id) else { return }
        loading.insert(agent.id)
        let id = agent.id, limit = limit, fileLimit = fileLimit, known = cache
        Task {
            // The newest come first, so a long history shows (and can be searched) while the rest is read.
            let batches = AsyncStream<Batch> { stream in
                Task.detached(priority: .userInitiated) {
                    let files = AgentSessionLog.sessionFiles(agentID: id, dataDirectory: dataDirectory).prefix(fileLimit)
                    var batch = Batch(), own = 0
                    for file in files where own < limit {
                        let summary: AgentSessionSummary?
                        if let cached = known[file.path], cached.modified == file.modified {
                            summary = cached.summary
                        } else {
                            summary = autoreleasepool { AgentSessionLog.summary(agentID: id, path: file.path, modified: file.modified) }
                            batch.read[file.path] = CachedSummary(modified: file.modified, summary: summary)
                        }
                        if let summary {
                            batch.summaries.append(summary)
                            if !ChatList.isFromTool(summary) { own += 1 }
                        }
                        if batch.read.count == Batch.size {
                            stream.yield(batch)
                            batch = Batch()
                        }
                    }
                    stream.yield(batch)
                    stream.finish()
                }
            }
            // A list that's already there stays until the new one is whole, so it never shrinks on a refresh.
            let isFirstRead = sessions[id] == nil
            var summaries: [AgentSessionSummary] = []
            for await batch in batches {
                cache.merge(batch.read) { $1 }
                summaries += batch.summaries
                if isFirstRead, !summaries.isEmpty { sessions[id] = summaries }
            }
            if sessions[id] != summaries { sessions[id] = summaries }
            loading.remove(id)
        }
    }

    /// The title a saved session is listed under.
    func title(of session: AgentSessionSummary) async -> String? {
        let path = session.path, agentID = session.agentID, modified = session.updated
        return await Task.detached(priority: .userInitiated) {
            AgentSessionLog.summary(agentID: agentID, path: path, modified: modified)?.title
        }.value
    }

    /// The conversation in a saved session, as finished turns.
    func transcript(of session: AgentSessionSummary) async -> [AgentTurn] {
        let path = session.path, agentID = session.agentID
        return await Task.detached(priority: .userInitiated) {
            guard let data = FileManager.default.contents(atPath: path) else { return [] }
            return AgentSessionLog.transcript(agentID: agentID, data: data)
        }.value
    }
}
