import CoreGraphics
import Testing
@testable import NotchyCore

@Suite struct SideDockGeometryTests {
    /// A 14-inch MacBook Pro below its menu bar, and displays to the right of and below-left of it.
    private static let builtIn = SideDockGeometry(area: CGRect(x: 0, y: 0, width: 1512, height: 950))
    private static let external = SideDockGeometry(area: CGRect(x: 1512, y: 120, width: 2560, height: 1415))
    private static let offset = SideDockGeometry(area: CGRect(x: -1920, y: -1080, width: 1920, height: 1055))

    private let dock = Self.builtIn
    private let tab = SideDockGeometry.tabSize

    private func closedWantsOpen(_ x: CGFloat, _ y: CGFloat) -> Bool {
        dock.wantsOpen(pointer: CGPoint(x: x, y: y), isOpen: false, shapeSize: tab)
    }

    private func openWantsOpen(_ x: CGFloat, _ y: CGFloat) -> Bool {
        dock.wantsOpen(pointer: CGPoint(x: x, y: y), isOpen: true, shapeSize: dock.openSize)
    }

    @Test func tabSitsAtTheMiddleOfTheRightEdge() {
        #expect(dock.rect(tab) == CGRect(x: 1482, y: 443, width: 30, height: 64))
    }

    @Test(arguments: [builtIn, external, offset])
    func shapesAreFlushRightAndCentredOnEveryScreen(dock: SideDockGeometry) {
        for size in [SideDockGeometry.tabSize, dock.openSize] {
            let rect = dock.rect(size)
            #expect(rect.size == size)
            #expect(rect.maxX == dock.area.maxX)
            #expect(rect.midY == dock.area.midY)
            #expect(dock.area.contains(rect))
        }
    }

    @Test(arguments: [builtIn, external, offset])
    func panelLeavesRoomAroundTheOpenDockButStopsAtTheRightEdge(dock: SideDockGeometry) {
        let open = dock.rect(dock.openSize)
        let panel = dock.panelFrame
        let padding = SideDockGeometry.edgePadding
        #expect(panel.contains(open))
        #expect(panel.maxX == dock.area.maxX)
        #expect(panel.minX == open.minX - padding)
        #expect(panel.minY == open.minY - padding)
        #expect(panel.maxY == open.maxY + padding)
    }

    @Test func openDockHasItsFullSizeWhereThereIsRoom() {
        #expect(dock.openSize == CGSize(width: 356, height: 640))
    }

    @Test func openDockShrinksToFitASmallScreen() {
        let short = SideDockGeometry(area: CGRect(x: 0, y: 0, width: 1024, height: 500))
        #expect(short.openSize == CGSize(width: 356, height: 452))
        let narrow = SideDockGeometry(area: CGRect(x: 0, y: 0, width: 300, height: 900))
        #expect(narrow.openSize.width == 300)
    }

    @Test func openDockIsNeverSmallerThanTheTab() {
        #expect(SideDockGeometry(area: CGRect(x: 0, y: 0, width: 1024, height: 80)).openSize.height == tab.height)
        #expect(SideDockGeometry(area: .zero).openSize == tab)
    }

    @Test func hoveringTheTabCountsIncludingAtTheVeryRightEdge() {
        let rect = dock.rect(tab)
        #expect(closedWantsOpen(rect.midX, rect.midY))
        #expect(closedWantsOpen(rect.minX - 3, rect.midY))
        // A pointer pinned to the edge can report x == maxX.
        #expect(closedWantsOpen(dock.area.maxX, rect.midY))
    }

    @Test func scrollBarAboveAndBelowTheTabIsLeftAlone() {
        let rect = dock.rect(tab)
        for x in [dock.area.maxX - 8, dock.area.maxX] {
            #expect(!closedWantsOpen(x, rect.maxY + 6))
            #expect(!closedWantsOpen(x, rect.minY - 6))
        }
        #expect(!closedWantsOpen(rect.minX - 6, rect.midY))
    }

    @Test func swollenTabIsHoverableAcrossItsWholeSize() {
        let swollen = CGSize(
            width: tab.width + SideDockGeometry.hoverSwell.width,
            height: tab.height + SideDockGeometry.hoverSwell.height
        )
        let pointer = CGPoint(x: dock.rect(swollen).minX + 1, y: dock.area.midY)
        #expect(dock.wantsOpen(pointer: pointer, isOpen: false, shapeSize: swollen))
        #expect(!dock.wantsOpen(pointer: pointer, isOpen: false, shapeSize: tab))
    }

    @Test func openDockForgivesMoreThanTheClosedTab() {
        // 10 pt out is between the two slops.
        let open = dock.rect(dock.openSize)
        #expect(openWantsOpen(open.minX - 10, open.midY))
        #expect(openWantsOpen(open.midX, open.maxY + 10))
        #expect(openWantsOpen(open.midX, open.minY - 10))
        #expect(openWantsOpen(dock.area.maxX, open.midY))
        #expect(!closedWantsOpen(dock.rect(tab).minX - 10, open.midY))

        #expect(!openWantsOpen(open.minX - 20, open.midY))
        #expect(!openWantsOpen(open.midX, open.maxY + 20))
        #expect(!openWantsOpen(open.midX, open.minY - 20))
    }

    @Test func pointerOnTheDisplayBesideThisOneDoesNotCount() {
        #expect(!closedWantsOpen(dock.area.maxX + 3, dock.area.midY))
        #expect(!openWantsOpen(dock.area.maxX + 3, dock.area.midY))
    }

    @Test func zonesFollowTheScreenTheDockIsOn() {
        let rect = Self.offset.rect(tab)
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        #expect(Self.offset.wantsOpen(pointer: centre, isOpen: false, shapeSize: tab))
        #expect(!dock.wantsOpen(pointer: centre, isOpen: false, shapeSize: tab))
    }

    @Test func pullingLeftOpensByDegreesAndStopsAtOne() {
        let start = CGPoint(x: 1500, y: 475)
        #expect(dock.pullProgress(from: start, to: start) == 0)
        #expect(dock.pullProgress(from: start, to: CGPoint(x: 1468, y: 475)) == 0.5)
        #expect(dock.pullProgress(from: start, to: CGPoint(x: 1436, y: 475)) == 1)
        #expect(dock.pullProgress(from: start, to: CGPoint(x: 900, y: 475)) == 1)
    }

    @Test func pullingRightOrStraightUpDoesNothing() {
        let start = CGPoint(x: 1490, y: 475)
        #expect(dock.pullProgress(from: start, to: CGPoint(x: 1512, y: 475)) == 0)
        #expect(dock.pullProgress(from: start, to: CGPoint(x: 1490, y: 800)) == 0)
    }

    // MARK: - On the left

    private static let left = SideDockGeometry(area: CGRect(x: 0, y: 0, width: 1512, height: 950), side: .left)
    private static let leftOffset = SideDockGeometry(area: CGRect(x: -1920, y: -1080, width: 1920, height: 1055), side: .left)

    @Test(arguments: [left, leftOffset])
    func onTheLeftEverythingIsFlushWithTheLeftEdge(dock: SideDockGeometry) {
        for size in [SideDockGeometry.tabSize, dock.openSize] {
            #expect(dock.rect(size).minX == dock.area.minX)
            #expect(dock.rect(size).midY == dock.area.midY)
        }
        #expect(dock.panelFrame.minX == dock.area.minX)
        #expect(dock.panelFrame.maxX == dock.rect(dock.openSize).maxX + SideDockGeometry.edgePadding)
    }

    @Test func onTheLeftTheTabIsHoverableAtTheVeryEdgeButNotFromTheNextDisplay() {
        let rect = Self.left.rect(tab)
        func wantsOpen(_ x: CGFloat) -> Bool {
            Self.left.wantsOpen(pointer: CGPoint(x: x, y: rect.midY), isOpen: false, shapeSize: tab)
        }
        #expect(wantsOpen(0))
        #expect(wantsOpen(rect.maxX + 3))
        #expect(!wantsOpen(rect.maxX + 6))
        #expect(!wantsOpen(-3))
    }

    @Test func onTheLeftTheOpenDockForgivesAStrayPointer() {
        let open = Self.left.rect(Self.left.openSize)
        func staysOpen(_ x: CGFloat) -> Bool {
            Self.left.wantsOpen(pointer: CGPoint(x: x, y: open.midY), isOpen: true, shapeSize: open.size)
        }
        #expect(staysOpen(open.maxX + 10))
        #expect(!staysOpen(open.maxX + 20))
    }

    @Test func onTheLeftTheTabIsPulledToTheRight() {
        let start = CGPoint(x: 10, y: 475)
        #expect(Self.left.pullProgress(from: start, to: CGPoint(x: 42, y: 475)) == 0.5)
        #expect(Self.left.pullProgress(from: start, to: CGPoint(x: 900, y: 475)) == 1)
        #expect(Self.left.pullProgress(from: start, to: CGPoint(x: 0, y: 475)) == 0)
    }

    @Test func onlyThePointerNearTheDocksOwnEdgeMatters() {
        #expect(dock.isNearEdge(CGPoint(x: 1500, y: 10)))
        #expect(!dock.isNearEdge(CGPoint(x: 20, y: 10)))
        #expect(Self.left.isNearEdge(CGPoint(x: 20, y: 10)))
        #expect(!Self.left.isNearEdge(CGPoint(x: 1500, y: 10)))
    }
}
