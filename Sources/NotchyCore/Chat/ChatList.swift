import Foundation

/// Puts an agent's past sessions in an order a person can scan: by when they were used, with
/// repeats gathered into one line and what other tools started kept apart. Pure, so it is tested.
public enum ChatList {
    /// One line of the list.
    public enum Item: Identifiable, Equatable, Sendable {
        case chat(AgentSessionSummary)
        /// Chats that would read as the same line over and over, newest first.
        case stack(id: String, chats: [AgentSessionSummary])

        public var id: String {
            switch self {
            case let .chat(chat): chat.id
            case let .stack(id, _): id
            }
        }
    }

    /// "Today" and what is in it.
    public struct Section: Identifiable, Equatable, Sendable {
        public let title: String
        public let items: [Item]
        public var id: String { title }
    }

    // MARK: - Whose they are

    /// Whether a tool ran the agent, not the user: such sessions sit in a temporary folder, or in
    /// one named by a code. There can be hundreds, all with the same title.
    public static func isFromTool(_ session: AgentSessionSummary) -> Bool {
        guard let folder = session.workingDirectory else { return false }
        let temporary = ["/tmp", "/private/tmp", "/var/folders", "/private/var/folders"]
        if temporary.contains(where: { folder == $0 || folder.hasPrefix($0 + "/") }) { return true }
        return (folder as NSString).pathComponents.contains { UUID(uuidString: $0) != nil }
    }

    /// A folder's name as people know it.
    public static func folderName(_ path: String, home: String) -> String {
        path == home ? "Home" : (path as NSString).lastPathComponent
    }

    // MARK: - In order

    /// How many chats with one title in one folder make a stack. Two may well be different chats.
    static let stackSize = 3

    /// The chats by day, newest first, without the empty sections.
    public static func sections(_ chats: [AgentSessionSummary], now: Date = .now,
                                calendar: Calendar = .current) -> [Section] {
        let titles = ["Today", "Yesterday", "Previous 7 days", "Previous 30 days", "Older"]
        let byAge = Dictionary(grouping: chats.sorted { $0.updated > $1.updated }) { chat in
            switch daysAgo(chat.updated, now: now, calendar: calendar) {
            case ...0: 0
            case 1: 1
            case ...7: 2
            case ...30: 3
            default: 4
            }
        }
        return titles.enumerated().compactMap { index, title in
            byAge[index].map { chats in
                Section(title: title, items: stacked(chats, atLeast: stackSize, prefix: title) {
                    "\($0.workingDirectory ?? "")\n\($0.title)"
                })
            }
        }
    }

    /// Sessions other tools started, one line for each title.
    public static func toolItems(_ chats: [AgentSessionSummary]) -> [Item] {
        stacked(chats.sorted { $0.updated > $1.updated }, atLeast: 2, prefix: "tools") { $0.title }
    }

    /// Gathers chats with the same key into a stack, in the place of the newest one.
    private static func stacked(_ chats: [AgentSessionSummary], atLeast size: Int, prefix: String,
                                key: (AgentSessionSummary) -> String) -> [Item] {
        let alike = Dictionary(grouping: chats, by: key)
        var placed: Set<String> = []
        return chats.compactMap { chat in
            let key = key(chat)
            guard let same = alike[key], same.count >= size else { return .chat(chat) }
            return placed.insert(key).inserted ? .stack(id: "\(prefix)\n\(key)", chats: same) : nil
        }
    }

    // MARK: - Search

    /// The chats whose title or folder has every word of `query`, in any order.
    public static func matching(_ chats: [AgentSessionSummary], _ query: String, home: String) -> [AgentSessionSummary] {
        let words = query.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return chats }
        return chats.filter { chat in
            let text = chat.title + "\n" + (chat.workingDirectory.map { folderName($0, home: home) } ?? "")
            return words.allSatisfy { text.localizedStandardContains($0) }
        }
    }

    // MARK: - When

    /// When a chat was last used, as short as its section allows: "12m", "5h", "14:32", "Mon", "3 Dec".
    public static func time(_ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current) -> String {
        var style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        switch daysAgo(date, now: now, calendar: calendar) {
        case ...0:
            let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
            return minutes < 1 ? "now" : minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h"
        case 1: style = style.hour().minute()
        case ...6: style = style.weekday(.abbreviated)
        default:
            style = style.day().month(.abbreviated)
            if calendar.component(.year, from: date) != calendar.component(.year, from: now) { style = style.year() }
        }
        return date.formatted(style)
    }

    /// Midnights between the two, so that late last night is yesterday.
    private static func daysAgo(_ date: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
}
