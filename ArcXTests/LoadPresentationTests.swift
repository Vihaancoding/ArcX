import XCTest
@testable import ArcX

/// How a page load is presented: no flash for fast loads, forward-only progress, a completion
/// that is seen, and nothing left on screen when a load fails or is cancelled.
final class LoadPresentationTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    func testAFastLoadNeverShowsAnything() {
        var load = LoadPresentation()
        let deadline = load.update(isLoading: true, estimated: 0.1, now: at(0))
        XCTAssertEqual(deadline, at(LoadPresentation.showDelay), "Asks to be checked again after the delay")
        XCTAssertFalse(load.indicator.isVisible)

        load.update(isLoading: false, estimated: 1, now: at(0.05))
        XCTAssertEqual(load.indicator, LoadIndicator(), "Finished inside the delay: nothing was ever shown")
    }

    func testALongerLoadShowsWithAHeadStartAndOnlyMovesForward() {
        var load = LoadPresentation()
        load.update(isLoading: true, estimated: 0, now: at(0))
        load.update(isLoading: true, estimated: 0, now: at(0.2))
        XCTAssertTrue(load.indicator.isVisible)
        XCTAssertGreaterThanOrEqual(load.indicator.progress, LoadPresentation.headStart)

        load.update(isLoading: true, estimated: 0.6, now: at(0.4))
        XCTAssertEqual(load.indicator.progress, 0.6, accuracy: 0.001)

        // A redirect makes WebKit's estimate start over; the bar must not go back.
        load.update(isLoading: true, estimated: 0.1, now: at(0.5))
        XCTAssertEqual(load.indicator.progress, 0.6, accuracy: 0.001)
    }

    func testCompletionIsShownThenRemoved() {
        var load = LoadPresentation()
        load.update(isLoading: true, estimated: 0.3, now: at(0))
        load.update(isLoading: true, estimated: 0.3, now: at(0.2))

        let removeAt = load.update(isLoading: false, estimated: 1, now: at(0.25))
        XCTAssertTrue(load.indicator.isFinishing)
        XCTAssertEqual(load.indicator.progress, 1)
        XCTAssertNotNil(removeAt)
        XCTAssertGreaterThanOrEqual(removeAt!.timeIntervalSince(at(0.2)), LoadPresentation.minVisible,
                                    "Visible long enough to be seen")

        load.update(isLoading: false, estimated: 1, now: removeAt!)
        XCTAssertEqual(load.indicator, LoadIndicator(), "Gone once the time is up: nothing stays stuck")
    }

    func testANewNavigationAfterCompletionStartsFresh() {
        var load = LoadPresentation()
        load.update(isLoading: true, estimated: 0.5, now: at(0))
        load.update(isLoading: true, estimated: 0.5, now: at(0.2))
        load.update(isLoading: false, estimated: 1, now: at(0.3))
        XCTAssertTrue(load.indicator.isFinishing)

        load.update(isLoading: true, estimated: 0.02, now: at(0.35))
        XCTAssertFalse(load.indicator.isFinishing)
        XCTAssertFalse(load.indicator.isVisible, "Back to the show delay, not a restarted bar")
    }

    func testBeingLoadedAgainWhileIdleDoesNothing() {
        var load = LoadPresentation()
        XCTAssertNil(load.update(isLoading: false, estimated: 0, now: at(0)))
        XCTAssertEqual(load.indicator, LoadIndicator())
    }
}
