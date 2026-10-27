import XCTest
@testable import ArcX

/// Pinned URLs (Arc's pinned-tab reset) and the extension installer's file handling.
@MainActor
final class PinnedTabAndExtensionTests: XCTestCase {
    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    func testPinnedTabStartsAtItsPinnedURL() {
        let tab = BrowserTab(url: URL(string: "https://mail.example.com/inbox"), title: "Mail", isPinned: true)
        XCTAssertEqual(tab.pinnedURL, URL(string: "https://mail.example.com/inbox"))
        XCTAssertFalse(tab.hasLeftPinnedURL)
    }

    func testNavigatingAwayIsDetectedButFragmentsAndSlashesAreNot() {
        let tab = BrowserTab(url: URL(string: "https://www.example.com/docs/"), title: "Docs", isPinned: true)
        tab.url = URL(string: "https://example.com/docs#intro")
        XCTAssertFalse(tab.hasLeftPinnedURL)
        tab.url = URL(string: "https://example.com/docs/page-2")
        XCTAssertTrue(tab.hasLeftPinnedURL)
        tab.url = URL(string: "https://example.com/docs?tab=2")
        XCTAssertTrue(tab.hasLeftPinnedURL)
    }

    func testHTTPSUpgradeIsTheSamePage() {
        let tab = BrowserTab(url: URL(string: "http://example.com/"), title: "Example", isPinned: true)
        tab.url = URL(string: "https://example.com/")
        XCTAssertFalse(tab.hasLeftPinnedURL)
    }

    func testTodayTabsHaveNoPinnedURL() {
        let tab = BrowserTab(url: URL(string: "https://example.com/a"), title: "A")
        tab.url = URL(string: "https://example.com/b")
        XCTAssertNil(tab.pinnedURL)
        XCTAssertFalse(tab.hasLeftPinnedURL)
    }

    func testUnpinningClearsThePinnedURL() {
        let tab = BrowserTab(url: URL(string: "https://example.com"), title: "Example", isPinned: true)
        tab.isPinned = false
        XCTAssertNil(tab.pinnedURL)
        XCTAssertNil(tab.record.pinnedURL)
    }

    func testPinnedURLSurvivesTheSession() throws {
        let tab = BrowserTab(url: URL(string: "https://calendar.example.com"), title: "Calendar", isPinned: true)
        tab.url = URL(string: "https://calendar.example.com/event/42")
        let restored = BrowserTab(record: try roundTrip(tab.record), pinned: true)
        XCTAssertEqual(restored.pinnedURL, URL(string: "https://calendar.example.com"))
        XCTAssertEqual(restored.url, URL(string: "https://calendar.example.com/event/42"))
        XCTAssertTrue(restored.hasLeftPinnedURL)
    }

    func testOlderSessionsUseTheSavedPageAsPinnedURL() throws {
        let legacy = TabRecord(id: UUID(), url: URL(string: "https://news.example.com"), title: "News")
        let restored = BrowserTab(record: try roundTrip(legacy), pinned: true)
        XCTAssertEqual(restored.pinnedURL, URL(string: "https://news.example.com"))
    }

    func testSiteZoomKeyIgnoresWWWAndNonWebPages() {
        XCTAssertEqual(SiteZoom.key(for: URL(string: "https://www.Example.com/a")), "example.com")
        XCTAssertNil(SiteZoom.key(for: URL(string: "about:blank")))
        XCTAssertNil(SiteZoom.key(for: URL(string: "file:///tmp/a.html")))
    }

    func testCRX3PayloadIsTheZipAfterTheHeader() throws {
        let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04, 0x0A, 0x00]
        let header: [UInt8] = [0xAA, 0xBB, 0xCC]
        var crx: [UInt8] = Array("Cr24".utf8)
        crx += [3, 0, 0, 0]
        crx += [UInt8(header.count), 0, 0, 0]
        crx += header
        crx += zip
        XCTAssertEqual(try ExtensionManager.zipPayload(ofCRX: Data(crx)), Data(zip))
    }

    func testCRX2PayloadSkipsKeyAndSignature() throws {
        let zip: [UInt8] = [0x50, 0x4B, 0x03, 0x04, 0x14, 0x00]
        var crx: [UInt8] = Array("Cr24".utf8)
        crx += [2, 0, 0, 0]  // version
        crx += [2, 0, 0, 0]  // key length
        crx += [1, 0, 0, 0]  // signature length
        crx += [9, 9, 7]     // key, signature
        crx += zip
        XCTAssertEqual(try ExtensionManager.zipPayload(ofCRX: Data(crx)), Data(zip))
    }

    func testNotACRXIsRejected() {
        XCTAssertThrowsError(try ExtensionManager.zipPayload(ofCRX: Data(repeating: 0, count: 64)))
    }
}

/// Renamed tabs keep their name over page-title changes and through every saved form of a tab.
@MainActor
final class TabRenameTests: XCTestCase {
    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    func testCustomTitleWinsOverPageTitle() {
        let tab = BrowserTab(url: URL(string: "https://mail.example.com"), title: "Inbox (3)")
        tab.customTitle = "Work Mail"
        tab.title = "Inbox (4)"
        XCTAssertEqual(tab.displayTitle, "Work Mail")
        XCTAssertEqual(tab.pageTitle, "Inbox (4)")
    }

    func testEmptyCustomTitleFallsBackToPageTitle() {
        let tab = BrowserTab(url: URL(string: "https://example.com"), title: "")
        tab.customTitle = ""
        XCTAssertEqual(tab.displayTitle, "example.com")
    }

    func testCustomTitleSurvivesTheSession() throws {
        let tab = BrowserTab(url: URL(string: "https://example.com"), title: "Example", isPinned: true)
        tab.customTitle = "📌 Docs"
        let restored = BrowserTab(record: try roundTrip(tab.record), pinned: true)
        XCTAssertEqual(restored.customTitle, "📌 Docs")
        XCTAssertEqual(restored.title, "Example")
    }

    func testOlderSessionsHaveNoCustomTitle() throws {
        let legacy = TabRecord(id: UUID(), url: URL(string: "https://example.com"), title: "Example")
        XCTAssertNil(BrowserTab(record: try roundTrip(legacy), pinned: false).customTitle)
    }
}
