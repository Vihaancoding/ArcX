import XCTest
@testable import ArcX

@MainActor
final class FullScreenEscapeTests: XCTestCase {
    private func outcome(last: TimeInterval? = nil, now: TimeInterval = 10, window: Bool = true,
                         page: Bool = false, other: Bool = false) -> FullScreenEscape.Outcome {
        FullScreenEscape.outcome(for: .init(now: now, lastEscape: last, windowIsFullScreen: window,
                                            pageIsFullScreen: page, somethingElseWantsEsc: other))
    }

    func testFirstEscGoesToThePageAndIsRemembered() {
        XCTAssertEqual(outcome(), .recordAndPassThrough)
    }

    func testPageFullScreenKeepsTheKeyThenSecondEscLeavesTheWindow() {
        XCTAssertEqual(outcome(page: true), .recordAndPassThrough)
        XCTAssertEqual(outcome(last: 9.5, now: 10, page: false), .exitWindowFullScreen)
    }

    func testSecondEscTooLateDoesNotLeaveFullScreen() {
        XCTAssertEqual(outcome(last: 5, now: 10), .recordAndPassThrough)
    }

    func testNothingHappensOutsideFullScreen() {
        XCTAssertEqual(outcome(last: 9.9, window: false), .passThrough)
    }

    func testOverlaysKeepTheirOwnEsc() {
        XCTAssertEqual(outcome(last: 9.9, other: true), .passThrough)
    }

    func testEscDuringPageFullScreenNeverExitsTheWindow() {
        XCTAssertEqual(outcome(last: 9.9, page: true), .recordAndPassThrough)
    }
}
