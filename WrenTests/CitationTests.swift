import XCTest
import AppKit
@testable import Wren

@MainActor
final class CitationTests: XCTestCase {
    private let accessed = CitationDate(year: 2026, month: 12, day: 14)
    private let url = URL(string: "https://www.example.com/birds")!

    private func metadata(authors: [String] = ["Jane Smith"], date: CitationDate? = CitationDate(year: 2024, month: 3, day: 5),
                          title: String = "Birds in Winter", site: String = "Example News") -> CitationMetadata {
        CitationMetadata(authors: authors.compactMap(CitationAuthor.parse), title: title, siteName: site, url: url,
                         published: date, accessed: accessed)
    }

    private func italics(_ citation: Citation) -> [String] {
        citation.runs.filter(\.italic).map(\.text)
    }

    // MARK: MLA 9

    func testMLAWithAuthorAndDate() {
        let citation = CitationFormatter.format(metadata(), style: .mla9)
        XCTAssertEqual(citation.plainText, "Smith, Jane. “Birds in Winter.” Example News, 5 Mar. 2024, www.example.com/birds.")
        XCTAssertEqual(italics(citation), ["Example News"])
    }

    func testMLAWithoutAuthorOrDate() {
        let citation = CitationFormatter.format(metadata(authors: [], date: nil), style: .mla9)
        XCTAssertEqual(citation.plainText,
                       "“Birds in Winter.” Example News, www.example.com/birds. Accessed 14 Dec. 2026.")
    }

    func testMLAMultipleAuthors() {
        let two = CitationFormatter.format(metadata(authors: ["Jane Smith", "John Doe"]), style: .mla9)
        XCTAssertTrue(two.plainText.hasPrefix("Smith, Jane, and John Doe. “Birds"))
        let three = CitationFormatter.format(metadata(authors: ["Jane Smith", "John Doe", "Ann Lee"]), style: .mla9)
        XCTAssertTrue(three.plainText.hasPrefix("Smith, Jane, et al. “Birds"))
    }

    // MARK: APA 7

    func testAPAWithAuthorAndDate() {
        let citation = CitationFormatter.format(metadata(authors: ["Jane Ann Smith"]), style: .apa7)
        XCTAssertEqual(citation.plainText, "Smith, J. A. (2024, March 5). Birds in Winter. Example News. https://www.example.com/birds")
        XCTAssertEqual(italics(citation), ["Birds in Winter"])
    }

    func testAPAWithoutAuthorOrDate() {
        let citation = CitationFormatter.format(metadata(authors: [], date: nil), style: .apa7)
        XCTAssertEqual(citation.plainText, "Birds in Winter. (n.d.). Example News. https://www.example.com/birds")
        XCTAssertEqual(italics(citation), ["Birds in Winter"])
    }

    func testAPAMultipleAndOrganisationAuthors() {
        let two = CitationFormatter.format(metadata(authors: ["Jane Smith", "John Doe"]), style: .apa7)
        XCTAssertTrue(two.plainText.hasPrefix("Smith, J., & Doe, J. (2024, March 5)."))
        let three = CitationFormatter.format(metadata(authors: ["Jane Smith", "John Doe", "Ann Lee"]), style: .apa7)
        XCTAssertTrue(three.plainText.hasPrefix("Smith, J., Doe, J., & Lee, A. (2024"))
        let organisation = CitationFormatter.format(metadata(authors: ["World Health Organization"],
                                                             date: CitationDate(year: 2023), site: "World Health Organization"),
                                                    style: .apa7)
        XCTAssertEqual(organisation.plainText, "World Health Organization. (2023). Birds in Winter. https://www.example.com/birds")
    }

    // MARK: Harvard

    func testHarvardWithAuthorAndDate() {
        let citation = CitationFormatter.format(metadata(), style: .harvard)
        XCTAssertEqual(citation.plainText,
                       "Smith, J. (2024) Birds in Winter. Available at: https://www.example.com/birds (Accessed: 14 December 2026).")
        XCTAssertEqual(italics(citation), ["Birds in Winter"])
    }

    func testHarvardWithoutAuthorUsesSiteAndNoDate() {
        let citation = CitationFormatter.format(metadata(authors: [], date: nil), style: .harvard)
        XCTAssertEqual(citation.plainText,
                       "Example News (n.d.) Birds in Winter. Available at: https://www.example.com/birds (Accessed: 14 December 2026).")
    }

    func testHarvardMultipleAuthors() {
        let two = CitationFormatter.format(metadata(authors: ["Jane Smith", "John Doe"]), style: .harvard)
        XCTAssertTrue(two.plainText.hasPrefix("Smith, J. and Doe, J. (2024)"))
        let four = CitationFormatter.format(metadata(authors: ["Jane Smith", "John Doe", "Ann Lee", "Bo Chen"]), style: .harvard)
        XCTAssertTrue(four.plainText.hasPrefix("Smith, J. et al. (2024)"))
    }

    // MARK: Metadata

    func testAuthorParsing() {
        XCTAssertEqual(CitationAuthor.parse("By Jane Smith"), .person(given: ["Jane"], family: "Smith"))
        XCTAssertEqual(CitationAuthor.parse("Smith, Jane"), .person(given: ["Jane"], family: "Smith"))
        XCTAssertEqual(CitationAuthor.parse("Ludwig van Beethoven"), .person(given: ["Ludwig"], family: "van Beethoven"))
        XCTAssertEqual(CitationAuthor.parse("BBC News"), .organisation("BBC News"))
        XCTAssertNil(CitationAuthor.parse("https://example.com/people/jane"))
        XCTAssertEqual(CitationAuthor.splitList("Jane Smith and John Doe"), ["Jane Smith", "John Doe"])
        XCTAssertEqual(CitationAuthor.splitList("Smith, Jane"), ["Smith, Jane"])
    }

    func testMetadataPrefersCitationTagsCanonicalAndStripsTracking() {
        var raw = CitationMetadata.Raw()
        raw.citationAuthors = ["Smith, Jane"]
        raw.metaAuthor = "Someone Else"
        raw.date = "2024-03-05T10:00:00Z"
        raw.title = "Birds in Winter"
        let page = URL(string: "https://www.example.com/birds?utm_source=x&id=7&fbclid=y#top")!
        let metadata = CitationMetadata(raw: raw, pageURL: page, fallbackTitle: "Tab", accessed: Date())
        XCTAssertEqual(metadata.authors, [.person(given: ["Jane"], family: "Smith")])
        XCTAssertEqual(metadata.published, CitationDate(year: 2024, month: 3, day: 5))
        XCTAssertEqual(metadata.siteName, "example.com", "No og:site_name: the host name")
        XCTAssertEqual(metadata.url.absoluteString, "https://www.example.com/birds?id=7")

        raw.canonical = "https://example.com/canonical-birds"
        let canonical = CitationMetadata(raw: raw, pageURL: page, fallbackTitle: "Tab", accessed: Date())
        XCTAssertEqual(canonical.url.absoluteString, "https://example.com/canonical-birds")
    }

    func testDateParsing() {
        XCTAssertEqual(CitationDate.parse("2024"), CitationDate(year: 2024))
        XCTAssertEqual(CitationDate.parse("2024/03"), CitationDate(year: 2024, month: 3))
        XCTAssertEqual(CitationDate.parse("March 5, 2024"), CitationDate(year: 2024, month: 3, day: 5))
        XCTAssertNil(CitationDate.parse("soon"))
    }

    func testNoticeFlagsMissingData() {
        XCTAssertEqual(CitationNotice.text(style: .mla9, metadata: metadata(authors: [], date: nil)),
                       "Copied MLA 9 citation. No author or date found, so check it.")
        XCTAssertEqual(CitationNotice.text(style: .apa7, metadata: metadata()), "Copied APA 7 citation.")
    }

    func testLastStyleIsRemembered() {
        let name = "WrenTests.citation.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertEqual(CitationStyle.saved(in: defaults), .mla9)
        CitationStyle.harvard.save(to: defaults)
        XCTAssertEqual(CitationStyle.saved(in: defaults), .harvard)
    }

    // MARK: Pasteboard

    func testPasteboardItemHasPlainRTFAndHTML() throws {
        let citation = CitationFormatter.format(metadata(), style: .mla9)
        let item = citation.pasteboardItem()
        XCTAssertEqual(item.string(forType: .string), citation.plainText)

        let html = try XCTUnwrap(item.string(forType: .html))
        XCTAssertTrue(html.contains("<i>Example News</i>"))
        XCTAssertFalse(html.contains("<i>Smith"))

        let rtfData = try XCTUnwrap(item.data(forType: .rtf))
        let rtf = try XCTUnwrap(String(data: rtfData, encoding: .utf8) ?? String(data: rtfData, encoding: .ascii))
        XCTAssertTrue(rtf.hasPrefix("{\\rtf"))
        // Read back: the site name is italic, the author is not.
        let attributed = try XCTUnwrap(NSAttributedString(rtf: rtfData, documentAttributes: nil))
        XCTAssertEqual(attributed.string.trimmingCharacters(in: .newlines), citation.plainText)
        func isItalic(_ text: String) -> Bool {
            let range = (attributed.string as NSString).range(of: text)
            guard range.location != NSNotFound,
                  let font = attributed.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return false }
            return font.fontDescriptor.symbolicTraits.contains(.italic) || font.italicAngle != 0
        }
        XCTAssertTrue(isItalic("Example News"))
        XCTAssertFalse(isItalic("Smith"))
    }

    func testHTMLEscapesPageText() {
        var citation = Citation()
        citation.add("<script>", italic: true)
        citation.add(" & more")
        XCTAssertEqual(citation.html, "<meta charset=\"utf-8\"><span><i>&lt;script&gt;</i> &amp; more</span>")
    }
}
