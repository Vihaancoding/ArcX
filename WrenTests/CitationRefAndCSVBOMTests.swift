import XCTest
@testable import Wren

/// Citations keep GitHub's `?ref=branch`; password CSVs saved with a byte order mark still import.
final class CitationRefAndCSVBOMTests: XCTestCase {
    func testCitationKeepsRefButDropsTracking() {
        let url = URL(string: "https://github.com/apple/swift/blob/main/README.md?ref=release/6.0&utm_source=x&fbclid=abc#top")!
        let clean = CitationMetadata.cleanURL(url)
        XCTAssertEqual(clean.absoluteString, "https://github.com/apple/swift/blob/main/README.md?ref=release/6.0")
        let shared = CitationMetadata.cleanURL(URL(string: "https://example.com/a?ref_src=twsrc")!)
        XCTAssertEqual(shared.absoluteString, "https://example.com/a")
    }

    func testCSVWithAByteOrderMarkParsesItsHeader() {
        let rows = PasswordCSV.parse("\u{FEFF}url,username,password\nhttps://example.com,me,secret\n")
        XCTAssertEqual(rows.first, ["url", "username", "password"])
        XCTAssertEqual(rows.count, 2)
    }

    func testCSVWithoutAByteOrderMarkIsUnchanged() {
        XCTAssertEqual(PasswordCSV.parse("url,password\nhttps://example.com,secret\n").first, ["url", "password"])
    }
}
