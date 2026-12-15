import Foundation

/// Reads Apple's `Cookies.binarycookies` file, which WebKit and Safari use to store cookies.
/// The layout (not an official spec) is: "cook", the page count and page sizes big-endian, then
/// pages whose cookie records are little-endian. Every read is bounds-checked, so a damaged or
/// unexpected file yields fewer cookies instead of a crash.
enum BinaryCookies {
    static func parse(_ data: Data, now: Date = Date()) -> [HTTPCookie] {
        let bytes = [UInt8](data)
        func be32(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            return Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
        }
        func le32(_ offset: Int) -> Int? {
            guard offset >= 0, offset + 4 <= bytes.count else { return nil }
            return Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
        }
        func double(_ offset: Int) -> Double? {
            guard offset >= 0, offset + 8 <= bytes.count else { return nil }
            var bits: UInt64 = 0
            for index in 0..<8 { bits |= UInt64(bytes[offset + index]) << (8 * UInt64(index)) }
            return Double(bitPattern: bits)
        }
        func string(at offset: Int, limit: Int) -> String? {
            guard offset >= 0, offset < limit, limit <= bytes.count else { return nil }
            guard let end = bytes[offset..<limit].firstIndex(of: 0) else { return nil }
            return String(bytes: bytes[offset..<end], encoding: .utf8)
        }

        guard bytes.count >= 8, bytes[0..<4].elementsEqual("cook".utf8), let pageCount = be32(4),
              pageCount >= 0, pageCount < 100_000 else { return [] }
        var pageSizes: [Int] = []
        for index in 0..<pageCount {
            guard let size = be32(8 + index * 4) else { return [] }
            pageSizes.append(size)
        }

        var cookies: [HTTPCookie] = []
        var pageStart = 8 + pageCount * 4
        for size in pageSizes {
            defer { pageStart += size }
            let pageEnd = pageStart + size
            guard size > 8, pageEnd <= bytes.count, let count = le32(pageStart + 4), count >= 0, count < 100_000 else { continue }
            for index in 0..<count {
                guard let relative = le32(pageStart + 8 + index * 4) else { break }
                let start = pageStart + relative
                guard let recordSize = le32(start), recordSize >= 48, start + recordSize <= pageEnd,
                      let flags = le32(start + 8),
                      let urlOffset = le32(start + 16), let nameOffset = le32(start + 20),
                      let pathOffset = le32(start + 24), let valueOffset = le32(start + 28),
                      let expiry = double(start + 40),
                      let domain = string(at: start + urlOffset, limit: start + recordSize),
                      let name = string(at: start + nameOffset, limit: start + recordSize),
                      let path = string(at: start + pathOffset, limit: start + recordSize),
                      let value = string(at: start + valueOffset, limit: start + recordSize),
                      !name.isEmpty, !domain.isEmpty else { continue }
                var properties: [HTTPCookiePropertyKey: Any] = [
                    .domain: domain, .name: name, .path: path.isEmpty ? "/" : path, .value: value,
                ]
                if flags & 1 != 0 { properties[.secure] = "TRUE" }
                if flags & 4 != 0 { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                if expiry > 0 {
                    let date = Date(timeIntervalSinceReferenceDate: expiry)
                    if date <= now { continue }
                    properties[.expires] = date
                } else {
                    // A session cookie would be forgotten when Wren quits, and the sign-in with
                    // it. Give it a month, so an imported login survives a restart.
                    properties[.expires] = now.addingTimeInterval(30 * 86_400)
                }
                if let cookie = HTTPCookie(properties: properties) { cookies.append(cookie) }
            }
        }
        return cookies
    }
}
