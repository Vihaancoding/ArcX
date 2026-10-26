import XCTest
@testable import ArcX

final class PeekAndPasswordTests: XCTestCase {
    func testSiteKeyGroupsSubdomains() {
        XCTAssertEqual(URLParser.siteKey(for: "mail.google.com"), "google.com")
        XCTAssertEqual(URLParser.siteKey(for: "google.com"), "google.com")
        XCTAssertEqual(URLParser.siteKey(for: "news.bbc.co.uk"), "bbc.co.uk")
        XCTAssertEqual(URLParser.siteKey(for: "192.168.1.10"), "192.168.1.10")
        XCTAssertNil(URLParser.siteKey(for: nil))
    }

    func testSameSiteDecidesWhatPinnedTabsPeek() {
        XCTAssertTrue(URLParser.isSameSite(URL(string: "https://docs.github.com/a"), URL(string: "https://github.com/")))
        XCTAssertFalse(URLParser.isSameSite(URL(string: "https://example.com/"), URL(string: "https://github.com/")))
    }

    func testWwwAndBareHostShareServerVariants() {
        XCTAssertEqual(KeychainStore.serverVariants("www.Example.com"), ["www.example.com", "example.com"])
        XCTAssertEqual(KeychainStore.serverVariants("example.com"), ["example.com", "www.example.com"])
    }
}
