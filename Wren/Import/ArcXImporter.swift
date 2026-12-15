import AppKit
import Security
import WebKit
import UniformTypeIdentifiers

/// File › Import from ArcX. ArcX was this app's name before it became Wren. The rename changed the
/// bundle ID, and a sandboxed app can't see another app's container, so the old data stays where
/// it was until the user points Wren at it. Reads only inside the folder the user grants and
/// never changes it.
@MainActor
final class ArcXImporter: ObservableObject {
    /// Where ArcX kept its files (`session.json`, `history.json`, `bookmarks.json`, …).
    nonisolated static let expectedFolder = "Library/Containers/local.arcx.browser/Data/Library/Application Support/ArcX"

    nonisolated static let notImportable = [
        "Website logins (cookies) are separate, optional step 4, since they let Wren act as you on those sites.",
        "Notes, the reading queue, Screen Time and Focus settings, and the Archive: left behind in ArcX’s folder.",
        "Open tabs keep their address and title, but not their back/forward history or scroll position.",
    ]

    /// What an ArcX folder holds, read once and applied later.
    struct Payload {
        var session: SessionRecord?
        var bookmarks: [Bookmark] = []
        var history: [HistoryEntry] = []

        var isEmpty: Bool { session == nil && bookmarks.isEmpty && history.isEmpty }
    }

    enum FolderError: LocalizedError, Equatable {
        case missing
        case notArcX

        var errorDescription: String? {
            switch self {
            case .missing:
                return "That folder doesn’t exist or Wren can’t read it."
            case .notArcX:
                return "That folder doesn’t look like ArcX’s data folder (no session.json, bookmarks.json or history.json). Choose the “ArcX” folder inside ~/Library/Containers/local.arcx.browser/Data/Library/Application Support."
            }
        }
    }

    @Published var folder: URL?
    @Published var payload = Payload()
    @Published var isWorking = false
    @Published var status: String?
    @Published var report = ImportReport()

    @Published var includeSpaces = true
    @Published var includeBookmarks = true
    @Published var includeHistory = true

    // MARK: Reading

    /// The contents of an ArcX data folder, or why it isn't one. Files that fail to decode are
    /// skipped, so a damaged history file doesn't block the rest.
    nonisolated static func read(folder: URL) -> Result<Payload, FolderError> {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .failure(.missing)
        }
        func load<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)) else { return nil }
            return try? JSONDecoder().decode(T.self, from: data)
        }
        var payload = Payload()
        payload.session = load(SessionRecord.self, Persistence.sessionFile)?.normalized()
        payload.bookmarks = load([Bookmark].self, Persistence.bookmarksFile) ?? []
        payload.history = load([HistoryEntry].self, Persistence.historyFile) ?? []
        return payload.isEmpty ? .failure(.notArcX) : .success(payload)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select ArcX’s data folder"
        panel.message = "Choose the “ArcX” folder in ~/Library/Containers/local.arcx.browser/Data/Library/Application Support. Wren only reads files inside the folder you choose."
        panel.prompt = "Use This Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = ArcImporter.realHomeDirectory.appendingPathComponent(Self.expectedFolder, isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        switch Self.read(folder: url) {
        case .success(let found):
            folder = url
            payload = found
            status = nil
        case .failure(let error):
            folder = nil
            payload = Payload()
            status = error.localizedDescription
        }
    }

    // MARK: Passwords

    /// How ArcX labelled the passwords it saved (the same text Wren now uses with another name).
    nonisolated static let oldDescriptions = ["ArcX saved password", "ArcX imported password"]

    /// One of ArcX's saved logins, read from the Keychain.
    struct SavedLogin: Equatable {
        let server: String
        let account: String
        let secure: Bool
        let password: Data
    }

    /// Reads the passwords ArcX saved. They belong to another app, so macOS asks for permission,
    /// once per password unless you choose Always Allow. A refusal skips only that password.
    nonisolated static func readSavedLogins() -> (logins: [SavedLogin], found: Int, refused: Int) {
        var rows: [[String: Any]] = []
        for description in oldDescriptions {
            let query: [String: Any] = [
                kSecClass as String: kSecClassInternetPassword,
                kSecAttrDescription as String: description,
                kSecReturnAttributes as String: true,
                kSecMatchLimit as String: kSecMatchLimitAll,
            ]
            var result: AnyObject?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let found = result as? [[String: Any]] {
                rows += found
            }
        }
        var logins: [SavedLogin] = []
        var refused = 0
        for row in rows {
            guard let server = row[kSecAttrServer as String] as? String,
                  let account = row[kSecAttrAccount as String] as? String else { continue }
            let protocolValue = row[kSecAttrProtocol as String] as? String
            let secure = protocolValue != (kSecAttrProtocolHTTP as String)
            var query: [String: Any] = [
                kSecClass as String: kSecClassInternetPassword,
                kSecAttrServer as String: server,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            if let description = row[kSecAttrDescription as String] as? String {
                query[kSecAttrDescription as String] = description
            }
            if let protocolValue { query[kSecAttrProtocol as String] = protocolValue }
            var result: AnyObject?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
                logins.append(SavedLogin(server: server, account: account, secure: secure, password: data))
            } else {
                refused += 1
            }
        }
        return (logins, rows.count, refused)
    }

    /// Copies ArcX's saved passwords into Wren's own Keychain items. Nothing is written to disk.
    func importPasswords() async {
        isWorking = true
        report = ImportReport()
        status = "Reading ArcX’s passwords… macOS may ask you to allow each one."
        let read = await Task.detached(priority: .userInitiated) { Self.readSavedLogins() }.value
        var saved = 0
        for login in read.logins {
            do {
                try KeychainStore.savePassword(server: login.server, account: login.account, password: login.password,
                                               secure: login.secure, description: KeychainStore.importedDescription)
                saved += 1
            } catch {
                report.errors.append("\(login.server): \(error.localizedDescription)")
            }
        }
        if read.found == 0 {
            report.skipped.append("No ArcX passwords were found in this Mac’s Keychain.")
        } else {
            report.imported.append("Passwords: \(saved) of \(read.found) saved to Wren")
            if read.refused > 0 {
                report.skipped.append("\(read.refused) passwords weren’t readable (access was refused). Run the import again and choose Allow.")
            }
        }
        isWorking = false
        status = "Import finished."
    }

    // MARK: Cookies (website logins)

    @Published var webKitFolder: URL?

    /// ArcX kept each profile's cookies in WebKit's own folder, next to (not inside) its data folder.
    nonisolated static let expectedWebKitFolder = "Library/Containers/local.arcx.browser/Data/Library/WebKit"

    func chooseWebKitFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select ArcX’s website data folder"
        panel.message = "Choose the “WebKit” folder in ~/Library/Containers/local.arcx.browser/Data/Library. It holds the cookies ArcX kept for each profile. Wren only reads it."
        panel.prompt = "Use This Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = ArcImporter.realHomeDirectory.appendingPathComponent(Self.expectedWebKitFolder, isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        webKitFolder = url
    }

    /// Every `Cookies.binarycookies` under the folder, with the profile ID found in its path.
    nonisolated static func cookieFiles(in folder: URL) -> [(profileID: UUID, file: URL)] {
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else { return [] }
        var found: [(UUID, URL)] = []
        for case let url as URL in walker where url.lastPathComponent == "Cookies.binarycookies" {
            if let id = url.pathComponents.reversed().compactMap({ UUID(uuidString: $0) }).first {
                found.append((id, url))
            }
        }
        return found
    }

    /// Puts ArcX's cookies into the matching Wren profiles, so sites are still signed in.
    /// Cookies that have already expired are skipped.
    func importCookies(into state: BrowserState) async {
        guard let folder = webKitFolder, let session = payload.session else {
            report.errors.append("Choose ArcX’s data folder first, then its WebKit folder.")
            return
        }
        isWorking = true
        report = ImportReport()
        status = "Reading ArcX’s cookies…"
        let accessing = folder.startAccessingSecurityScopedResource()
        defer {
            if accessing { folder.stopAccessingSecurityScopedResource() }
            isWorking = false
            status = "Import finished."
        }
        let map = Self.profileMap(for: session, in: state)
        let files = await Task.detached(priority: .userInitiated) { () -> [(UUID, [HTTPCookie])] in
            Self.cookieFiles(in: folder).compactMap { entry in
                guard let data = try? Data(contentsOf: entry.file) else { return nil }
                return (entry.profileID, BinaryCookies.parse(data))
            }
        }.value
        var total = 0
        var unmatched = 0
        for (oldID, cookies) in files {
            guard let profile = map[oldID] else { unmatched += cookies.count; continue }
            let store = profile.dataStore.httpCookieStore
            var added = 0
            for cookie in cookies {
                await store.setCookie(cookie)
                added += 1
            }
            total += added
            report.imported.append("Cookies for “\(profile.name)”: \(added)")
        }
        if files.isEmpty {
            report.errors.append("No cookie files (Cookies.binarycookies) found in that folder. Choose ArcX’s “WebKit” folder: ~/Library/Containers/local.arcx.browser/Data/Library/WebKit.")
        } else if total == 0 {
            let readable = files.reduce(0) { $0 + $1.1.count }
            report.errors.append("Found \(files.count) cookie file\(files.count == 1 ? "" : "s"), but \(readable == 0 ? "no cookies could be read from them (the file layout may differ on this macOS)" : "none belong to a profile in the ArcX data folder you chose").")
        } else {
            report.skipped.append("Quit and reopen Wren, then check a site. A site that also checks the browser may still ask you to sign in.")
        }
        if unmatched > 0 {
            report.skipped.append("\(unmatched) cookies belonged to a profile that isn’t in the ArcX data folder you chose.")
        }
    }

    // MARK: Import

    func runImport(into state: BrowserState) {
        guard folder != nil else { return }
        isWorking = true
        report = ImportReport()
        apply(payload, to: state, spaces: includeSpaces, bookmarks: includeBookmarks, history: includeHistory)
        isWorking = false
        status = "Import finished."
    }

    /// Merges the payload into the running browser. Nothing is removed: spaces with the same name
    /// are merged, and tabs, favorites, bookmarks and history that are already here are skipped.
    func apply(_ payload: Payload, to state: BrowserState, spaces: Bool = true, bookmarks: Bool = true, history: Bool = true) {
        // Old profile ID → the profile that now holds its spaces and history.
        var profileMap: [UUID: Profile] = [:]

        if spaces, let session = payload.session {
            var created = 0, merged = 0, pinned = 0, open = 0, favorites = 0
            profileMap = Self.profileMap(for: session, in: state)
            for record in session.spaces {
                let profile = record.profileID.flatMap { profileMap[$0] } ?? state.profiles[0]
                let space: Space
                if let existing = state.spaces.first(where: { $0.name.caseInsensitiveCompare(record.name) == .orderedSame }) {
                    space = existing
                    merged += 1
                } else {
                    let color = record.colorHex.isEmpty ? Space.palette[state.spaces.count % Space.palette.count] : record.colorHex
                    space = Space(name: record.name, colorHex: color, icon: SpaceIcon.validated(record.icon), profileID: profile.id)
                    state.spaces.append(space)
                    created += 1
                }
                var known = Set(space.allTabs.compactMap { $0.url?.absoluteString })
                for tab in record.pinned {
                    guard let url = tab.url, known.insert(url.absoluteString).inserted else { continue }
                    space.pinnedTabs.append(BrowserTab(record: Self.fresh(tab), pinned: true))
                    pinned += 1
                }
                for tab in record.tabs {
                    guard let url = tab.url, known.insert(url.absoluteString).inserted else { continue }
                    space.tabs.append(BrowserTab(record: Self.fresh(tab), pinned: false))
                    open += 1
                }
                for favorite in record.favorites ?? [] where !space.favorites.contains(where: { $0.url == favorite.url }) {
                    var copy = favorite
                    copy.id = UUID()
                    space.favorites.append(copy)
                    favorites += 1
                }
            }
            state.ensureDistinctSpaceIcons()
            // Drop the untouched starter space once real ones arrived.
            if created > 0, let placeholder = state.spaces.first, placeholder.name == "Personal",
               placeholder.allTabs.isEmpty, placeholder.favorites.isEmpty, state.spaces.count > 1,
               !session.spaces.contains(where: { $0.name.caseInsensitiveCompare("Personal") == .orderedSame }) {
                state.deleteSpace(placeholder)
            }
            report.imported.append("Spaces: \(created) created, \(merged) merged into existing spaces")
            report.imported.append("Pinned tabs: \(pinned), open tabs: \(open), favorites: \(favorites)")
        }

        if bookmarks {
            let added = state.addBookmarks(payload.bookmarks.map { var copy = $0; copy.id = UUID(); return copy })
            report.imported.append("Bookmarks: \(added) added (\(payload.bookmarks.count - added) already here)")
        }

        if history {
            let fallback = state.currentProfileID ?? state.profiles.first?.id
            let entries = payload.history.map { entry -> HistoryEntry in
                var copy = entry
                copy.id = UUID()
                copy.profileID = entry.profileID.flatMap { profileMap[$0]?.id } ?? fallback
                return copy
            }
            let added = state.mergeHistory(entries)
            report.imported.append("History: \(added) entries added")
        }

        for line in Self.notImportable.prefix(2) { report.skipped.append(line) }
        state.objectWillChange.send()
        state.saveNow(synchronously: false)
    }

    /// ArcX profile ID → the Wren profile with the same name, created when there isn't one.
    static func profileMap(for session: SessionRecord, in state: BrowserState) -> [UUID: Profile] {
        var map: [UUID: Profile] = [:]
        for oldProfile in session.profiles ?? [] {
            map[oldProfile.id] = state.profiles.first {
                $0.name.caseInsensitiveCompare(oldProfile.name) == .orderedSame
            } ?? state.addProfile(name: oldProfile.name)
        }
        return map
    }

    /// A tab copied from ArcX gets a new identity and no saved WebKit page state, which belonged
    /// to the old app's web views.
    private nonisolated static func fresh(_ record: TabRecord) -> TabRecord {
        var copy = record
        copy.id = UUID()
        copy.interactionState = nil
        return copy
    }
}
