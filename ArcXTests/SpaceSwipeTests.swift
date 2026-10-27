import XCTest
@testable import ArcX

/// The sidebar's two-finger space swipe: it must track the fingers 1:1, resist past the first
/// and last space, and switch on distance or a flick.
@MainActor
final class SpaceSwipeTests: XCTestCase {
    private let width: CGFloat = 250

    /// Spaces A, B, C on one profile; `selected` is current. The sidebar is 250 pt wide.
    private func makeState(selected: Int = 1) -> BrowserState {
        let profile = UUID()
        let records = ["A", "B", "C"].map {
            SpaceRecord(id: UUID(), name: $0, colorHex: Space.palette[0], icon: Space.icons[0],
                        profileID: profile, pinned: [], tabs: [])
        }
        let state = BrowserState(session: SessionRecord(version: SessionRecord.currentVersion,
                                                        profiles: [ProfileRecord(id: profile, name: "Default")],
                                                        spaces: records, selectedSpaceID: records[selected].id,
                                                        sidebarVisible: true))
        state.swipe.sidebarFrame = CGRect(x: 0, y: 0, width: width, height: 700)
        return state
    }

    /// Feeds a swipe of `steps` finger movements of `dx` points each, `interval` seconds apart.
    @discardableResult
    private func drag(_ swipe: SpaceSwipeController, dx: CGFloat, steps: Int, interval: TimeInterval) -> Bool {
        var time: TimeInterval = 100
        swipe.process(.began(overSidebar: true), dx: 0, dy: 0, time: time)
        var consumed = false
        for _ in 0..<steps {
            time += interval
            consumed = swipe.process(.changed, dx: dx, dy: 0, time: time) || consumed
        }
        return consumed
    }

    private func waitForSettle() {
        let settled = expectation(description: "swipe settled")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { settled.fulfill() }
        wait(for: [settled], timeout: 3)
    }

    func testPagesFollowTheFingersOneToOne() {
        let state = makeState()
        XCTAssertTrue(drag(state.swipe, dx: -10, steps: 8, interval: 0.016))
        XCTAssertEqual(state.swipe.offset, -80, accuracy: 0.001)
    }

    func testOffsetStopsAtOnePage() {
        let state = makeState()
        drag(state.swipe, dx: -40, steps: 10, interval: 0.016)
        XCTAssertEqual(state.swipe.offset, -width, accuracy: 0.001)
    }

    func testFirstSpaceResistsSwipingFurtherLeft() {
        let state = makeState(selected: 0)
        drag(state.swipe, dx: 20, steps: 10, interval: 0.016)
        XCTAssertGreaterThan(state.swipe.offset, 0)
        XCTAssertLessThan(state.swipe.offset, 40, "No previous space, so the pages only rubber-band")
    }

    func testSwipingPastTheThresholdSwitchesToTheNextSpace() {
        let state = makeState()
        let next = state.spaces[2]
        drag(state.swipe, dx: -10, steps: 10, interval: 0.1)   // 100 pt, slowly

        // On screen the next page first slides into place; without a window SwiftUI finishes
        // the animation at once, so only the end state is checked.
        XCTAssertTrue(state.swipe.process(.ended, dx: 0, dy: 0, time: 200))
        waitForSettle()
        XCTAssertTrue(state.currentSpace === next)
        XCTAssertEqual(state.swipe.offset, 0)
        XCTAssertFalse(state.swipe.isSettling)
    }

    func testAQuickFlickSwitchesEvenWhenShort() {
        let state = makeState()
        let previous = state.spaces[0]
        drag(state.swipe, dx: 15, steps: 3, interval: 0.008)    // 45 pt in 24 ms

        state.swipe.process(.ended, dx: 0, dy: 0, time: 200)
        waitForSettle()
        XCTAssertTrue(state.currentSpace === previous)
    }

    func testAShortSlowSwipeSpringsBack() {
        let state = makeState()
        let current = state.currentSpace
        drag(state.swipe, dx: -10, steps: 4, interval: 0.1)     // 40 pt, slowly

        state.swipe.process(.ended, dx: 0, dy: 0, time: 200)
        XCTAssertEqual(state.swipe.offset, 0)
        XCTAssertFalse(state.swipe.isSettling)
        XCTAssertTrue(state.currentSpace === current)
    }

    func testCancelledSwipeNeverSwitches() {
        let state = makeState()
        let current = state.currentSpace
        drag(state.swipe, dx: -20, steps: 10, interval: 0.016)

        state.swipe.process(.cancelled, dx: 0, dy: 0, time: 200)
        waitForSettle()
        XCTAssertTrue(state.currentSpace === current)
        XCTAssertEqual(state.swipe.offset, 0)
    }

    func testVerticalScrollingIsLeftToTheTabList() {
        let state = makeState()
        let swipe = state.swipe
        swipe.process(.began(overSidebar: true), dx: 0, dy: 0, time: 0)
        let consumed = swipe.process(.changed, dx: 1, dy: 12, time: 0.016)
        XCTAssertFalse(consumed)
        XCTAssertFalse(swipe.process(.changed, dx: -30, dy: 0, time: 0.032), "Once vertical, the gesture stays a scroll")
        XCTAssertEqual(swipe.offset, 0)
    }

    func testSwipesOutsideTheSidebarAreIgnored() {
        let state = makeState()
        let swipe = state.swipe
        swipe.process(.began(overSidebar: false), dx: 0, dy: 0, time: 0)
        XCTAssertFalse(swipe.process(.changed, dx: -30, dy: 0, time: 0.016))
        XCTAssertEqual(swipe.offset, 0)
    }
}
