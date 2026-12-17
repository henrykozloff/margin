import CoreGraphics
import Testing
@testable import MarginKit

struct PanelPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 340, height: 200)

    @Test func goesToTheRightOfTheSelectionWithTopsAligned() {
        let anchor = CGRect(x: 300, y: 500, width: 400, height: 60)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: screen)
        #expect(frame.minX == anchor.maxX + PanelPlacement.gap)
        #expect(frame.maxY == anchor.maxY)
    }

    @Test func goesToTheLeftWhenTheRightIsFull() {
        let anchor = CGRect(x: 900, y: 500, width: 400, height: 60)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: screen)
        #expect(frame.maxX == anchor.minX - PanelPlacement.gap)
    }

    @Test func goesBelowWhenNeitherSideFits() {
        let anchor = CGRect(x: 100, y: 500, width: 1240, height: 40)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: screen)
        #expect(frame.maxY == anchor.minY - PanelPlacement.gap)
    }

    @Test func goesAboveWhenThereIsNoRoomBelow() {
        let anchor = CGRect(x: 100, y: 60, width: 1240, height: 40)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: screen)
        #expect(frame.minY == anchor.maxY + PanelPlacement.gap)
    }

    @Test func staysOnScreenNearTheTop() {
        let anchor = CGRect(x: 300, y: 880, width: 200, height: 40)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: screen)
        #expect(screen.contains(frame))
        #expect(frame.maxY == screen.maxY - PanelPlacement.gap)
    }

    @Test func rightEdgeModeHugsTheEdge() {
        let anchor = CGRect(x: 300, y: 500, width: 200, height: 40)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: screen, mode: .rightEdge)
        #expect(frame.maxX == screen.maxX - PanelPlacement.gap)
        #expect(frame.maxY == anchor.maxY)
    }

    @Test func growingKeepsTheTopEdge() {
        let start = CGRect(x: 500, y: 600, width: 340, height: 100)
        let grown = PanelPlacement.resize(start, toHeight: 250, visible: screen)
        #expect(grown.maxY == start.maxY)
        #expect(grown.height == 250)
    }

    @Test func growingPastTheBottomPushesThePanelUp() {
        let start = CGRect(x: 500, y: 40, width: 340, height: 100)
        let grown = PanelPlacement.resize(start, toHeight: 300, visible: screen)
        #expect(grown.minY == screen.minY + PanelPlacement.gap)
        #expect(grown.height == 300)
    }

    @Test func worksOnASecondScreen() {
        let second = CGRect(x: 1440, y: -200, width: 1920, height: 1080)
        let anchor = CGRect(x: 1600, y: 300, width: 300, height: 30)
        let frame = PanelPlacement.frame(size: size, anchor: anchor, visible: second)
        #expect(second.contains(frame))
        #expect(frame.minX == anchor.maxX + PanelPlacement.gap)
    }

    @Test func convertsAccessibilityRects() {
        let ax = CGRect(x: 10, y: 100, width: 50, height: 20)
        let rect = PanelPlacement.appKitRect(fromAX: ax, mainScreenHeight: 900)
        #expect(rect == CGRect(x: 10, y: 780, width: 50, height: 20))
    }
}
