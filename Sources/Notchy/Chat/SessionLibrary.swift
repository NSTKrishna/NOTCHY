import Foundation
import Observation
import NotchyCore

/// Each agent's past sessions, read from its own logs in the background and cached by file date,
/// for the notch's History and Folders pages.
@MainActor
@Observable
final class SessionLibrary {
    /// Newest first, per agent id.
    private(set) var sessions: [String: [AgentSessionSummary]] = [:]
    private(set) var loading: Set<String> = []

    /// How many of the newest sessions are listed.
    private let limit = 200
    /// Summaries already read, keyed by file path, with the file date they were read at.
    private var cache: [String: CachedSummary] = [:]

    struct CachedSummary: Sendable {
        let modified: Date
        let summary: AgentSessionSummary?
    }

    func sessions(for agentID: String, in folder: String? = nil) -> [AgentSessionSummary] {
        let all = sessions[agentID] ?? []
        guard let folder else { return all }
        return all.filter { $0.workingDirectory == folder }
    }

    func folders(for agentID: String) -> [AgentFolderSummary] {
        AgentFolderSummary.group(sessions[agentID] ?? [])
    }

    /// Re-reads an agent's session list. Only new or changed files are parsed.
    func refresh(_ agent: DetectedAgent) {
        guard let dataDirectory = agent.dataDirectory, !loading.contains(agent.id) else { return }
        loading.insert(agent.id)
        let id = agent.id, limit = limit, known = cache
        Task {
            let (summaries, updated) = await Task.detached(priority: .userInitiated) {
                var updated: [String: CachedSummary] = [:]
                let files = AgentSessionLog.sessionFiles(agentID: id, dataDirectory: dataDirectory).prefix(limit)
                let summaries = files.compactMap { file -> AgentSessionSummary? in
                    if let cached = known[file.path], cached.modified == file.modified { return cached.summary }
                    let summary = AgentSessionLog.summary(agentID: id, path: file.path, modified: file.modified)
                    updated[file.path] = CachedSummary(modified: file.modified, summary: summary)
                    return summary
                }
                return (summaries, updated)
            }.value
            cache.merge(updated) { $1 }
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
