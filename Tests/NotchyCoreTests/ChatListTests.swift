import Foundation
import Testing
@testable import NotchyCore

@Suite struct ChatListTests {
    private static let home = "/Users/me"
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
        return calendar
    }()
    /// Wednesday 23 December 2026, 15:00.
    private static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 15))!

    private func chat(_ id: String, _ title: String? = nil, in folder: String? = "/Users/me/app", hoursAgo: Double = 1) -> AgentSessionSummary {
        AgentSessionSummary(id: id, agentID: "claude-code", title: title ?? id, workingDirectory: folder,
                            updated: Self.now.addingTimeInterval(-hoursAgo * 3600), path: "/x/\(id)")
    }

    private func sections(_ chats: [AgentSessionSummary]) -> [ChatList.Section] {
        ChatList.sections(chats, now: Self.now, calendar: Self.calendar)
    }

    @Test func chatsAreInSectionsByDayNewestFirst() {
        let result = sections([chat("old", hoursAgo: 24 * 60), chat("b", hoursAgo: 3), chat("a", hoursAgo: 1),
                               chat("night", hoursAgo: 16), chat("week", hoursAgo: 24 * 7), chat("month", hoursAgo: 24 * 8)])
        #expect(result.map(\.title) == ["Today", "Yesterday", "Previous 7 days", "Previous 30 days", "Older"])
        #expect(result.map { $0.items.map(\.id) } == [["a", "b"], ["night"], ["week"], ["month"], ["old"]])
    }

    @Test func emptySectionsAreLeftOutAndAClockAheadIsToday() {
        #expect(sections([]).isEmpty)
        #expect(sections([chat("ahead", hoursAgo: -30)]).map(\.title) == ["Today"])
    }

    @Test func threeOfTheSameBecomeOneLineInTheNewestOnesPlace() {
        let result = sections([chat("1", "Report", hoursAgo: 2), chat("x", hoursAgo: 3), chat("2", "Report", hoursAgo: 4),
                               chat("3", "Report", hoursAgo: 5)])
        guard case let .stack(_, chats) = result[0].items.first else { Issue.record("no stack"); return }
        #expect(chats.map(\.id) == ["1", "2", "3"])
        #expect(result[0].items.count == 2)
    }

    @Test func twoAlikeOrTheSameTitleElsewhereStayApart() {
        #expect(sections([chat("1", "Report"), chat("2", "Report")])[0].items.count == 2)
        #expect(sections([chat("1", "Report"), chat("2", "Report"), chat("3", "Report", in: "/Users/me/other")])[0].items.count == 3)
    }

    @Test func stacksInDifferentSectionsHaveDifferentIDs() {
        let days = [1.0, 2, 3, 25, 26, 27].map { chat("\($0)", "Report", hoursAgo: $0) }
        #expect(Set(sections(days).flatMap(\.items).map(\.id)).count == 2)
    }

    @Test(arguments: ["/private/tmp/work", "/tmp", "/var/folders/ab/T/x",
                      "/Users/me/Library/App/workspaces/28B1FB0C-6466-4A18-B6E9-545C72EC63C6",
                      "/Users/me/b745b399-d865-49cb-b277-bdfd8623bcf1/repo"])
    func temporaryAndCodeNamedFoldersAreTools(folder: String) {
        #expect(ChatList.isFromTool(chat("a", in: folder)))
    }

    @Test(arguments: ["/Users/me", "/Users/me/app", "/Users/me/tmp", "/tmpfiles/app", nil])
    func theUsersOwnFoldersAreNot(folder: String?) {
        #expect(!ChatList.isFromTool(chat("a", in: folder)))
    }

    @Test func toolChatsAreOneLineForEachTitleWhateverTheirFolder() {
        let items = ChatList.toolItems([chat("1", "Bot", in: "/tmp/a", hoursAgo: 1), chat("2", "Other", in: "/tmp/b", hoursAgo: 2),
                                        chat("3", "Bot", in: "/tmp/c", hoursAgo: 90)])
        #expect(items.count == 2)
        #expect(items.last?.id == "2")
    }

    @Test func searchLooksForEveryWordInTitleAndFolder() {
        let chats = [chat("a", "Fix the login bug"), chat("b", "Résumé page", in: "/Users/me/site"), chat("c", "Notes", in: Self.home)]
        func found(_ query: String) -> [String] { ChatList.matching(chats, query, home: Self.home).map(\.id) }
        #expect(found("LOGIN") == ["a"])
        #expect(found("app bug") == ["a"])
        #expect(found("resume site") == ["b"])
        #expect(found("home") == ["c"])
        #expect(found("login site") == [])
        #expect(found("  ") == ["a", "b", "c"])
    }

    @Test func timesAreAsShortAsTheirSectionAllows() {
        func time(_ hours: Double) -> String {
            ChatList.time(Self.now.addingTimeInterval(-hours * 3600), now: Self.now, calendar: Self.calendar,
                          locale: Locale(identifier: "en_GB"))
        }
        #expect(time(0) == "now")
        #expect(time(0.2) == "12m")
        #expect(time(5) == "5h")
        #expect(time(16) == "23:00")
        #expect(time(24 * 2) == "Mon")
        #expect(time(24 * 20) == "3 Dec")
        #expect(time(24 * 365) == "23 Dec 2025")
    }

    @Test func theHomeFolderIsCalledHome() {
        #expect(ChatList.folderName("/Users/me", home: Self.home) == "Home")
        #expect(ChatList.folderName("/Users/me/app", home: Self.home) == "app")
    }
}
