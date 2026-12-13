import CoreGraphics
import Testing
@testable import NotchyCore

/// A 14-inch MacBook Pro at its default scaled resolution: 1512 × 982 pt, notch ~185 × 32 pt.
private let builtIn = NotchGeometry(
    screenFrame: CGRect(x: 0, y: 0, width: 1512, height: 982),
    safeAreaTop: 32,
    auxiliaryTopLeftWidth: 663.5,
    auxiliaryTopRightWidth: 663.5,
    menuBarHeight: 32
)

/// An external display with no notch, arranged to the right of the built-in one.
private let external = NotchGeometry(
    screenFrame: CGRect(x: 1512, y: 0, width: 2560, height: 1440),
    safeAreaTop: 0,
    auxiliaryTopLeftWidth: nil,
    auxiliaryTopRightWidth: nil,
    menuBarHeight: 25
)

@Test func physicalNotchSizeComesFromTheAuxiliaryAreas() {
    #expect(builtIn.hasPhysicalNotch)
    #expect(builtIn.closedSize == CGSize(width: 185, height: 32))
    #expect(builtIn.closedRect == CGRect(x: 663.5, y: 950, width: 185, height: 32))
}

@Test func screenWithoutNotchGetsADrawnOneTheHeightOfTheMenuBar() {
    #expect(!external.hasPhysicalNotch)
    #expect(external.closedSize == CGSize(width: NotchGeometry.fallbackNotchWidth, height: 25))
    #expect(external.closedRect.midX == external.screenFrame.midX)
    #expect(external.closedRect.maxY == external.screenFrame.maxY)
}

@Test func hiddenMenuBarFallsBackToADefaultHeight() {
    let geometry = NotchGeometry(
        screenFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        safeAreaTop: 0, auxiliaryTopLeftWidth: nil, auxiliaryTopRightWidth: nil, menuBarHeight: 0
    )
    #expect(geometry.closedSize.height == NotchGeometry.fallbackNotchHeight)
}

private let openSize = CGSize(width: 540, height: 300)

@Test func shapesAreTopCenteredAndThePanelLeavesRoomAroundThem() {
    let open = builtIn.shapeRect(openSize)
    #expect(open.midX == builtIn.closedRect.midX)
    #expect(open.maxY == builtIn.screenFrame.maxY)
    let panel = builtIn.panelFrame(for: openSize)
    #expect(panel.contains(open))
    #expect(panel.maxY == builtIn.screenFrame.maxY)
    #expect(panel.width == openSize.width + 2 * NotchGeometry.edgePadding)
    #expect(panel.height == openSize.height + NotchGeometry.edgePadding)
}

@Test func panelIsOnlyAsBigAsTheShapeItHolds() {
    let small = builtIn.panelFrame(for: builtIn.closedSize)
    let big = builtIn.panelFrame(for: openSize)
    #expect(small.height < big.height)
    #expect(small.width < big.width)
}

@Test func hoveringTheNotchOpensItIncludingAtTheVeryTopEdge() {
    let notch = builtIn.closedRect
    let size = builtIn.closedSize
    #expect(builtIn.wantsOpen(pointer: CGPoint(x: notch.midX, y: notch.midY), isOpen: false, shapeSize: size))
    // NSEvent.mouseLocation reports y == maxY when the pointer is pinned to the top.
    #expect(builtIn.wantsOpen(pointer: CGPoint(x: notch.midX, y: builtIn.screenFrame.maxY), isOpen: false, shapeSize: size))
    // Just beside the notch is forgiven.
    #expect(builtIn.wantsOpen(pointer: CGPoint(x: notch.minX - 4, y: notch.midY), isOpen: false, shapeSize: size))
}

@Test func pointerElsewhereOnTheMenuBarDoesNotOpenIt() {
    let notch = builtIn.closedRect
    let size = builtIn.closedSize
    #expect(!builtIn.wantsOpen(pointer: CGPoint(x: notch.minX - 40, y: notch.midY), isOpen: false, shapeSize: size))
    #expect(!builtIn.wantsOpen(pointer: CGPoint(x: notch.midX, y: notch.minY - 30), isOpen: false, shapeSize: size))
}

@Test func widerClosedPreviewIsHoverableAcrossItsWholeWidth() {
    let preview = CGSize(width: builtIn.closedSize.width + 190, height: builtIn.closedSize.height + 28)
    let pointer = CGPoint(x: builtIn.closedRect.minX - 60, y: builtIn.screenFrame.maxY - 40)
    #expect(builtIn.wantsOpen(pointer: pointer, isOpen: false, shapeSize: preview))
    #expect(!builtIn.wantsOpen(pointer: pointer, isOpen: false, shapeSize: builtIn.closedSize))
}

@Test func openNotchStaysOpenAnywhereOverItAndClosesOutside() {
    let open = builtIn.shapeRect(openSize)
    #expect(builtIn.wantsOpen(pointer: CGPoint(x: open.minX + 10, y: open.minY + 10), isOpen: true, shapeSize: openSize))
    #expect(builtIn.wantsOpen(pointer: CGPoint(x: open.midX, y: open.minY - 6), isOpen: true, shapeSize: openSize))
    #expect(!builtIn.wantsOpen(pointer: CGPoint(x: open.midX, y: open.minY - 60), isOpen: true, shapeSize: openSize))
    #expect(!builtIn.wantsOpen(pointer: CGPoint(x: open.maxX + 60, y: open.midY), isOpen: true, shapeSize: openSize))
}

@Test func zonesFollowTheScreenTheNotchIsOn() {
    let center = CGPoint(x: external.closedRect.midX, y: external.closedRect.midY)
    #expect(external.wantsOpen(pointer: center, isOpen: false, shapeSize: external.closedSize))
    #expect(!builtIn.wantsOpen(pointer: center, isOpen: false, shapeSize: builtIn.closedSize))
}
