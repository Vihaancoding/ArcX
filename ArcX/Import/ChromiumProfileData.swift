import Foundation

/// Reading a Chromium profile folder (`User Data/<profile>`): bookmarks, history, passwords and
/// cookies. Shared by the Arc and Dia importers. Databases are always copied to a temporary
/// folder first, because the browser may be running and locking them.
enum ChromiumProfileData {
    /// "Default", then the preferred names, then every "Profile N" folder, each once and only if it exists.
    static func profileDirectories(in userData: URL, preferred: [String]) -> [(name: String, url: URL)] {
        var names = ["Default"] + preferred
        if let contents = try? FileManager.default.contentsOfDirectory(atPath: userData.path) {
            names += contents.filter { $0.hasPrefix("Profile ") }.sorted()
        }
        var seen = Set<String>()
        return names.compactMap { name in
            guard seen.insert(name).inserted else { return nil }
            let url = userData.appendingPathComponent(name, isDirectory: true)
            return FileManager.default.fileExists(atPath: url.path) ? (name, url) : nil
        }
    }

    /// The `Bookmarks` JSON file of a profile.
    static func readBookmarks(at file: URL) throws -> [Bookmark] {
        try ChromiumBookmarksParser.parse(data: Data(contentsOf: file))
    }

    /// The newest 10,000 visited http(s) pages, read from a temporary copy of `History`.
    static func readHistory(at file: URL) throws -> [HistoryEntry] {
        let copy = try ChromiumFiles.copyDatabase(file)
        defer { try? FileManager.default.removeItem(at: copy.directory) }
        let database = try SQLiteDatabase(path: copy.file.path)
        var entries: [HistoryEntry] = []
        let handler: (SQLiteRow) -> Void = { row in
            guard let string = row.string(0), let url = URL(string: string),
                  let scheme = url.scheme, scheme == "http" || scheme == "https",
                  let date = ChromiumFiles.date(fromChromeTime: row.int64(2)) else { return }
            entries.append(HistoryEntry(url: url, title: row.string(1) ?? "", date: date))
        }
        do {
            try database.query("SELECT url, title, last_visit_time FROM urls WHERE hidden = 0 ORDER BY last_visit_time DESC LIMIT 10000", row: handler)
        } catch {
            entries.removeAll()
            try database.query("SELECT url, title, last_visit_time FROM urls ORDER BY last_visit_time DESC LIMIT 10000", row: handler)
        }
        return entries
    }

    /// Decrypts `Login Data` and saves each password in the login Keychain. Nothing decrypted is kept elsewhere.
    static func importPasswords(from file: URL, decryptor: ChromiumDecryptor) -> (saved: Int, skipped: Int, error: String?) {
        do {
            let copy = try ChromiumFiles.copyDatabase(file)
            defer { try? FileManager.default.removeItem(at: copy.directory) }
            let database = try SQLiteDatabase(path: copy.file.path)
            var saved = 0
            var skipped = 0
            var firstError: String?
            try database.query("SELECT origin_url, username_value, password_value FROM logins") { row in
                guard let origin = row.string(0), let url = URL(string: origin), let host = url.host(),
                      let blob = row.data(2), let password = decryptor.decrypt(blob), !password.isEmpty else {
                    skipped += 1
                    return
                }
                do {
                    try KeychainStore.savePassword(server: host, account: row.string(1) ?? "", password: password,
                                                   secure: url.scheme != "http")
                    saved += 1
                } catch {
                    skipped += 1
                    if firstError == nil { firstError = error.localizedDescription }
                }
            }
            return (saved, skipped, firstError)
        } catch {
            return (0, 0, error.localizedDescription)
        }
    }

    static func readCookies(from file: URL, decryptor: ChromiumDecryptor) -> (cookies: [HTTPCookie], skipped: Int, error: String?) {
        do {
            let copy = try ChromiumFiles.copyDatabase(file)
            defer { try? FileManager.default.removeItem(at: copy.directory) }
            let database = try SQLiteDatabase(path: copy.file.path)

            // Cookie DB schema 24+ prefixes the plaintext with SHA256(host) (32 bytes).
            var schemaVersion = 0
            try? database.query("SELECT value FROM meta WHERE key = 'version'") { row in
                schemaVersion = Int(row.string(0) ?? "") ?? 0
            }

            var cookies: [HTTPCookie] = []
            var skipped = 0
            let now = Date()
            let handler: (SQLiteRow, Bool) -> Void = { row, hasSameSite in
                guard let host = row.string(0), let name = row.string(1) else {
                    skipped += 1
                    return
                }
                var value = row.string(2) ?? ""
                if value.isEmpty, let blob = row.data(3) {
                    guard var plain = decryptor.decrypt(blob) else {
                        skipped += 1
                        return
                    }
                    if schemaVersion >= 24 && plain.count >= 32 { plain = plain.dropFirst(32) }
                    guard let string = String(data: Data(plain), encoding: .utf8) else {
                        skipped += 1
                        return
                    }
                    value = string
                }
                var properties: [HTTPCookiePropertyKey: Any] = [
                    .domain: host,
                    .path: (row.string(4).flatMap { $0.isEmpty ? nil : $0 }) ?? "/",
                    .name: name,
                    .value: value
                ]
                if let expires = ChromiumFiles.date(fromChromeTime: row.int64(5)) {
                    guard expires > now else {
                        skipped += 1
                        return
                    }
                    properties[.expires] = expires
                } else {
                    properties[.discard] = "TRUE"
                }
                if row.int64(6) != 0 { properties[.secure] = "TRUE" }
                if row.int64(7) != 0 { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
                if hasSameSite {
                    switch row.int64(8) {
                    case 1: properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax.rawValue
                    case 2: properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteStrict.rawValue
                    default: break
                    }
                }
                if let cookie = HTTPCookie(properties: properties) {
                    cookies.append(cookie)
                } else {
                    skipped += 1
                }
            }

            do {
                try database.query("SELECT host_key, name, value, encrypted_value, path, expires_utc, is_secure, is_httponly, samesite FROM cookies") { row in
                    handler(row, true)
                }
            } catch {
                cookies.removeAll()
                skipped = 0
                try database.query("SELECT host_key, name, value, encrypted_value, path, expires_utc, is_secure, is_httponly FROM cookies") { row in
                    handler(row, false)
                }
            }
            return (cookies, skipped, nil)
        } catch {
            return ([], 0, error.localizedDescription)
        }
    }
}
