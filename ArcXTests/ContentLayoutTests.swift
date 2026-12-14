import XCTest
@testable import ArcX

/// At the 760 pt window minimum the page area can be under 500 pt: split view and the summary
/// panel must fit in it without clipping or raising the window's minimum width.
final class ContentLayoutTests: XCTestCase {
    func testSummarySitsBesideThePageWhenThereIsRoom() {
        let wide = ContentLayout.summary(available: 1200, split: false)
        XCTAssertEqual(wide, ContentLayout.Summary(width: 300, floats: false))

        // 760 pt window, sidebar at its widest share: about 448 pt for the page.
        let narrow = ContentLayout.summary(available: 448, split: false)
        XCTAssertFalse(narrow.floats)
        XCTAssertLessThanOrEqual(narrow.width + ContentLayout.pageMinWidth, 448)
        XCTAssertGreaterThanOrEqual(narrow.width, ContentLayout.summaryMinWidth)
    }

    func testSummaryFloatsWhenSplitViewNeedsTheWidth() {
        let summary = ContentLayout.summary(available: 448, split: true)
        XCTAssertTrue(summary.floats)
        XCTAssertLessThanOrEqual(summary.width, 448)
        XCTAssertGreaterThan(summary.width, 0)
    }

    func testTwoSplitPanesFitTheNarrowestPage() {
        XCTAssertLessThanOrEqual(ContentLayout.splitPaneMinWidth * 2 + 1, 448)
    }
}
