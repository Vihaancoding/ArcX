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

    /// A page that needs no network, so the test measures ownership and not a download.
    private let localPage = UITestSupport.page("Lifecycle")

    /// A weak reference held in a box, read inside an autorelease pool: reading a weak variable
    /// directly in the test body can park a strong reference in the test's own pool, which would
    /// keep the web view alive and make a correct release look like a leak.
    private final class WeakWebView {
        weak var value: WKWebView?
        var isGone: Bool { autoreleasepool { value == nil } }
    }

    /// Creates the tab (and so its web view) inside its own pool: WebKit and AppKit calls hand back
    /// autoreleased references, and the test method's pool would hold them until it returns.
    /// In the app the main run loop drains its pool every event, so this only matters here.
    private func makeTab(in state: BrowserState, url: URL?) throws -> BrowserTab {
        var tab: BrowserTab?
        autoreleasepool { tab = state.newTab(url: url, select: false) }
        return try XCTUnwrap(tab)
    }

    private func track(_ tab: BrowserTab) -> WeakWebView {
        let box = WeakWebView()
        autoreleasepool { box.value = tab.webView }
        return box
    }

    // Controls: if a plain WKWebView is not released in this environment either, the tab tests below
    // measure WebKit, not ArcX. Each step adds one piece of ArcX's own setup.

    func testControlPlainWebViewIsReleased() {
        let box = WeakWebView()
        autoreleasepool { box.value = WKWebView(frame: .zero, configuration: WKWebViewConfiguration()) }
        XCTAssertTrue(waitUntil(20) { box.isGone }, "A bare WKWebView should be released")
    }

    func testControlArcXConfiguredWebViewIsReleased() throws {
        let state = makeState()
        let profile = try XCTUnwrap(state.profiles.first)
        let box = WeakWebView()
        autoreleasepool {
            let webView = state.makeWebView(configuration: state.makeConfiguration(for: profile))
            box.value = webView
        }
        XCTAssertTrue(waitUntil(20) { box.isGone }, "A web view built with ArcX's configuration should be released")
    }

    func testControlAttachedAndDetachedWebViewIsReleased() throws {
        let state = makeState()
        let profile = try XCTUnwrap(state.profiles.first)
        let tab = BrowserTab(url: nil, title: "Control")
        let box = WeakWebView()
        autoreleasepool {
            let webView = state.makeWebView(configuration: state.makeConfiguration(for: profile))
            tab.attach(webView: webView, controller: WebViewController(tab: tab, state: state))
            box.value = webView
            tab.detachWebView()
        }
        XCTAssertTrue(waitUntil(20) { box.isGone }, "Attaching ArcX's controller and detaching it should release the view")
    }

    func testSleepingATabReleasesItsWebViewAndKeepsItsPage() throws {
        let state = makeState()
        let tab = try makeTab(in: state, url: localPage)
        let webView = track(tab)
        XCTAssertFalse(webView.isGone, "Waking creates the web view")

        autoreleasepool { tab.detachWebView() }

        XCTAssertNil(tab.webView)
        XCTAssertTrue(tab.isAsleep)
        XCTAssertEqual(tab.url, localPage, "The sleeping tab still knows its page")
        XCTAssertTrue(waitUntil(20) { webView.isGone }, "Nothing may keep the web view alive after the tab lets go")
    }

    func testAWebViewThatNeverLoadedIsReleasedToo() throws {
        let state = makeState()
        let tab = try makeTab(in: state, url: nil)
        let webView = track(tab)
        XCTAssertFalse(webView.isGone)

        autoreleasepool { tab.detachWebView() }

        XCTAssertTrue(waitUntil(20) { webView.isGone }, "An idle web view is released as soon as the tab drops it")
    }

    func testClosingATabReleasesItsWebView() throws {
        let state = makeState()
        let tab = try makeTab(in: state, url: localPage)
        let webView = track(tab)
        XCTAssertFalse(webView.isGone)

        autoreleasepool { state.closeTab(tab) }

        XCTAssertNil(tab.webView)
        XCTAssertTrue(waitUntil(20) { webView.isGone }, "The closed tab's web view is released")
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
