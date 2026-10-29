import XCTest
import WebKit
@testable import ArcX

/// Sleeping or closing a tab must let go of its web view (and with it the WebContent process),
/// while the tab keeps what it needs to come back: URL, title and session state.
@MainActor
final class TabLifecycleTests: XCTestCase {
    private func makeState() -> BrowserState {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [],
                                    sidebarVisible: true).normalized()
        return BrowserState(session: session)
    }

    private func waitUntil(_ timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        return condition()
    }

    func testSleepingATabReleasesItsWebViewAndKeepsItsPage() throws {
        let state = makeState()
        let url = try XCTUnwrap(URL(string: "https://example.com/sleep"))
        let tab = try XCTUnwrap(state.newTab(url: url, select: false))
        weak var webView: WKWebView? = tab.webView
        XCTAssertNotNil(webView, "Waking creates the web view")

        tab.detachWebView()

        XCTAssertNil(tab.webView)
        XCTAssertTrue(tab.isAsleep)
        XCTAssertEqual(tab.url, url, "The sleeping tab still knows its page")
        XCTAssertTrue(waitUntil { webView == nil }, "Nothing may keep the web view alive after the tab lets go")
    }

    func testClosingATabReleasesItsWebView() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: URL(string: "https://example.com/close"), select: false))
        weak var webView: WKWebView? = tab.webView
        weak var weakTab: BrowserTab? = tab
        XCTAssertNotNil(webView)

        state.closeTab(tab)

        XCTAssertNil(tab.webView)
        XCTAssertTrue(waitUntil { webView == nil }, "The closed tab's web view is released")
        _ = weakTab
    }

    func testWakingASleepingTabCreatesANewWebView() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: URL(string: "https://example.com/wake"), select: false))
        tab.detachWebView()
        XCTAssertTrue(tab.isAsleep)

        state.wake(tab)

        XCTAssertNotNil(tab.webView)
        XCTAssertFalse(tab.isAsleep)
    }

    func testDetachingResetsLoadingState() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: URL(string: "https://example.com/loading"), select: false))
        tab.isLoading = true
        tab.progress = 0.4
        tab.refreshLoadIndicator()

        tab.detachWebView()

        XCTAssertFalse(tab.isLoading)
        XCTAssertEqual(tab.loadIndicator, LoadIndicator(), "A sleeping tab never shows a stale loading indicator")
    }
}
