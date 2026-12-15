import XCTest
@testable import Wren

/// The binary cookie reader, with a file built here to the same layout. It proves the reader is
/// consistent with that layout and survives damaged input; it was not checked against a real file.
final class BinaryCookiesTests: XCTestCase {
    private func le32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * $0)) & 0xff) } }
    private func be32(_ value: Int) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * (3 - $0))) & 0xff) } }
    private func double(_ value: Double) -> [UInt8] { (0..<8).map { UInt8((value.bitPattern >> (8 * UInt64($0))) & 0xff) } }

    private func record(domain: String, name: String, path: String, value: String, flags: Int, expiry: Double) -> [UInt8] {
        let strings = [domain, name, path, value].map { Array($0.utf8) + [0] }
        var offsets: [Int] = []
        var cursor = 56
        for string in strings { offsets.append(cursor); cursor += string.count }
        var bytes = le32(cursor) + le32(0) + le32(flags) + le32(0)
        for offset in offsets { bytes += le32(offset) }
        bytes += [UInt8](repeating: 0, count: 8) + double(expiry) + double(0)
        for string in strings { bytes += string }
        return bytes
    }

    private func file(_ records: [[UInt8]]) -> Data {
        var page: [UInt8] = [0, 0, 1, 0] + le32(records.count)
        var offset = 8 + records.count * 4 + 4
        for record in records { page += le32(offset); offset += record.count }
        page += [0, 0, 0, 0]
        for record in records { page += record }
        return Data(Array("cook".utf8) + be32(1) + be32(page.count) + page)
    }

    func testReadsCookiesAndFlags() {
        let future = Date().timeIntervalSinceReferenceDate + 86_400
        let data = file([
            record(domain: ".example.com", name: "sid", path: "/", value: "abc", flags: 5, expiry: future),
            record(domain: "site.test", name: "pref", path: "/app", value: "dark", flags: 0, expiry: future),
        ])
        let cookies = BinaryCookies.parse(data)
        XCTAssertEqual(cookies.count, 2)
        let sid = cookies.first { $0.name == "sid" }
        XCTAssertEqual(sid?.value, "abc")
        XCTAssertEqual(sid?.domain, ".example.com")
        XCTAssertEqual(sid?.isSecure, true)
        XCTAssertEqual(sid?.isHTTPOnly, true)
        XCTAssertEqual(cookies.first { $0.name == "pref" }?.path, "/app")
    }

    func testExpiredCookiesAreSkipped() {
        let past = Date().timeIntervalSinceReferenceDate - 86_400
        let data = file([record(domain: ".example.com", name: "old", path: "/", value: "x", flags: 0, expiry: past)])
        XCTAssertTrue(BinaryCookies.parse(data).isEmpty)
    }

    func testSessionCookiesGetAnExpiryAndSurviveARestart() {
        let data = file([record(domain: ".example.com", name: "session", path: "/", value: "x", flags: 0, expiry: 0)])
        let cookies = BinaryCookies.parse(data)
        XCTAssertEqual(cookies.count, 1)
        XCTAssertNotNil(cookies.first?.expiresDate, "a cookie with no expiry would be dropped when Wren quits")
        XCTAssertFalse(cookies.first?.isSessionOnly ?? true)
    }

    func testDamagedFilesGiveNoCookiesAndNoCrash() {
        XCTAssertTrue(BinaryCookies.parse(Data()).isEmpty)
        XCTAssertTrue(BinaryCookies.parse(Data("not cookies at all".utf8)).isEmpty)
        let future = Date().timeIntervalSinceReferenceDate + 86_400
        var data = file([record(domain: ".example.com", name: "sid", path: "/", value: "abc", flags: 0, expiry: future)])
        data.removeLast(20)
        XCTAssertNoThrow(BinaryCookies.parse(data))
    }
}
