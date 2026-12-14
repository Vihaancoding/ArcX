import AppKit
import WebKit
import UniformTypeIdentifiers

struct ImportReport {
    var imported: [String] = []
    var skipped: [String] = []
    var errors: [String] = []

    var isEmpty: Bool { imported.isEmpty && skipped.isEmpty && errors.isEmpty }
}

/// File › Import from Arc. Reads only what the user explicitly grants via NSOpenPanel
/// (security-scoped access); no sandbox exemptions are assumed.
@MainActor
final class ArcImporter: ObservableObject {
    nonisolated static let notImportable = [
        "Extensions — Arc doesn’t export them. Add each one again in Settings › Extensions (unpacked folder, .zip or .crx, macOS 15.4+).",
        "Boosts — Arc-specific CSS/JS page modifications. Re-creating them would require injecting user scripts, which ArcX deliberately avoids.",
        "Easels and Notes — Arc-only document formats with no WebKit equivalent.",
        "Split-view layouts — the tabs are imported individually; re-open split view with ⌃⇧=.",
        "Little Arc, Air Traffic Control rules, Library media and Arc Max features."
    ]

    @Published var arcFolder: URL?
    @Published var isWorking = false
    @Published var status: String?
    @Published var report = ImportReport()

    @Published var includeSidebar = true
    @Published var includeBookmarks = true
    @Published var includeHistory = true

    /// The user's real home directory (FileManager's home points inside the sandbox container).
    static var realHomeDirectory: URL {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    // MARK: Folder selection

    func chooseArcFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Arc’s data folder"
        panel.message = "Select ~/Library/Application Support/Arc so ArcX can read your Arc data. ArcX only reads files inside the folder you choose."
        panel.prompt = "Use This Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = Self.realHomeDirectory
            .appendingPathComponent("Library/Application Support/Arc", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let fm = FileManager.default
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let hasSidebar = fm.fileExists(atPath: url.appendingPathComponent("StorableSidebar.json").path)
        let hasUserData = fm.fileExists(atPath: url.appendingPathComponent("User Data").path)
        if hasSidebar || hasUserData {
            arcFolder = url
            status = nil
        } else {
            arcFolder = nil
            status = "That folder doesn’t look like Arc’s data folder (no StorableSidebar.json or “User Data”). Choose ~/Library/Application Support/Arc."
        }
    }

    private func profileDirectories(in folder: URL, preferred: [String]) -> [(name: String, url: URL)] {
        ChromiumProfileData.profileDirectories(in: folder.appendingPathComponent("User Data", isDirectory: true),
                                               preferred: preferred)
    }

    // MARK: Standard import (spaces, tabs, bookmarks, history)

    func runStandardImport(into state: BrowserState) async {
        guard let folder = arcFolder else { return }
        isWorking = true
        report = ImportReport()
        let accessing = folder.startAccessingSecurityScopedResource()
        defer {
            if accessing { folder.stopAccessingSecurityScopedResource() }
            isWorking = false
            status = "Import finished."
        }

        var profiles: [String] = []

        if includeSidebar {
            status = "Reading StorableSidebar.json…"
            let sidebarURL = folder.appendingPathComponent("StorableSidebar.json")
            do {
                let parsed = try await Task.detached(priority: .userInitiated) {
                    try ArcSidebarParser.parse(contentsOf: sidebarURL)
                }.value
                profiles = parsed.spaces.map { $0.profile }
                apply(parsed, to: state)
            } catch {
                report.errors.append("Spaces & tabs: \(error.localizedDescription)")
            }
        }

        let profileDirs = profileDirectories(in: folder, preferred: profiles)

        if includeBookmarks {
            status = "Reading bookmarks…"
            var total: [Bookmark] = []
            for profile in profileDirs {
                let file = profile.url.appendingPathComponent("Bookmarks")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                do {
                    let items = try await Task.detached(priority: .userInitiated) {
                        try ChromiumProfileData.readBookmarks(at: file)
                    }.value
                    total += items
                } catch {
                    report.errors.append("Bookmarks (\(profile.name)): \(error.localizedDescription)")
                }
            }
            let added = state.addBookmarks(total)
            report.imported.append("Bookmarks: \(added) added (\(total.count - added) duplicates skipped)")
        }

        if includeHistory {
            status = "Reading history (copying the database first, since Arc may be running)…"
            var entries: [HistoryEntry] = []
            for profile in profileDirs {
                let file = profile.url.appendingPathComponent("History")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                // History stays with the matching ArcX profile; unmatched Arc profiles go to the first one.
                let profileID = (state.profile(forArcProfile: profile.name, creating: false) ?? state.profiles.first)?.id
                do {
                    let read = try await Task.detached(priority: .userInitiated) {
                        try ChromiumProfileData.readHistory(at: file)
                    }.value
                    entries += read.map { entry in
                        var entry = entry
                        entry.profileID = profileID
                        return entry
                    }
                } catch {
                    report.errors.append("History (\(profile.name)): \(error.localizedDescription)")
                }
            }
            let added = state.mergeHistory(entries)
            report.imported.append("History: \(added) entries added")
        }

        state.saveNow(synchronously: false)
    }

    private func apply(_ parsed: ParsedArcSidebar, to state: BrowserState) {
        var createdSpaces = 0
        var mergedSpaces = 0
        var pinnedCount = 0
        var openCount = 0
        var folders = Set<String>()
        var firstImportedSpace: Space?
        /// The first imported space of each Arc profile, which receives that profile's favorites.
        var spaceForArcProfile: [String: Space] = [:]

        for parsedSpace in parsed.spaces {
            let space: Space
            if let existing = state.spaces.first(where: { $0.name.caseInsensitiveCompare(parsedSpace.name) == .orderedSame }) {
                space = existing
                state.adoptArcProfile(parsedSpace.profile, for: state.profile(for: existing))
                mergedSpaces += 1
            } else {
                let color = parsedSpace.colorHex ?? Space.palette[(state.spaces.count) % Space.palette.count]
                // Spaces from the same Arc profile share one ArcX profile, as they did in Arc.
                let profile = state.profile(forArcProfile: parsedSpace.profile, creating: true) ?? state.profiles[0]
                space = Space(name: parsedSpace.name, colorHex: color, icon: SpaceIcon.validated(parsedSpace.icon),
                              profileID: profile.id)
                state.spaces.append(space)
                createdSpaces += 1
            }

            if firstImportedSpace == nil { firstImportedSpace = space }
            if spaceForArcProfile[parsedSpace.profile] == nil { spaceForArcProfile[parsedSpace.profile] = space }

            var known = Set(space.allTabs.compactMap { $0.url?.absoluteString })
            for tab in parsedSpace.pinned where known.insert(tab.url.absoluteString).inserted {
                space.pinnedTabs.append(BrowserTab(url: tab.url, title: tab.title, isPinned: true, folder: tab.folder))
                if let folder = tab.folder { folders.insert("\(space.id)/\(folder)") }
                pinnedCount += 1
            }
            for tab in parsedSpace.unpinned where known.insert(tab.url.absoluteString).inserted {
                space.tabs.append(BrowserTab(url: tab.url, title: tab.title))
                openCount += 1
            }
        }

        state.ensureDistinctSpaceIcons()

        // Arc keeps one favorites list per profile, not per space. ArcX favorites belong to a
        // space, so each profile's list goes to the first imported space of that profile (which
        // uses the matching ArcX profile), never to every space.
        var favoritesAdded = 0
        var favoriteSpaces: [String] = []
        for favorite in parsed.favorites {
            guard let target = favorite.profile.flatMap({ spaceForArcProfile[$0] }) ?? firstImportedSpace ?? state.currentSpace,
                  !target.favorites.contains(where: { $0.url == favorite.url }) else { continue }
            target.favorites.append(Bookmark(title: favorite.title, url: favorite.url))
            favoritesAdded += 1
            if !favoriteSpaces.contains(target.name) { favoriteSpaces.append(target.name) }
        }

        // Remove the untouched default space if Arc spaces replaced it.
        if createdSpaces > 0, let placeholder = state.spaces.first,
           placeholder.name == "Personal", placeholder.allTabs.isEmpty, placeholder.favorites.isEmpty,
           state.spaces.count > 1,
           !parsed.spaces.contains(where: { $0.name.caseInsensitiveCompare("Personal") == .orderedSame }) {
            state.deleteSpace(placeholder)
        }

        report.imported.append("Spaces: \(createdSpaces) created, \(mergedSpaces) merged into existing spaces")
        report.imported.append("Pinned tabs: \(pinnedCount) (in \(folders.count) folders)")
        report.imported.append("Open (unpinned) tabs: \(openCount)")
        if favoritesAdded > 0 {
            let names = favoriteSpaces.map { "“\($0)”" }.joined(separator: ", ")
            report.imported.append("Favorites: \(favoritesAdded), added to \(names)")
        } else {
            report.imported.append("Favorites: \(favoritesAdded)")
        }
        for (kind, count) in parsed.skipped.sorted(by: { $0.key < $1.key }) {
            report.skipped.append("\(kind): \(count)")
        }
        report.skipped.append(contentsOf: parsed.warnings)
        state.objectWillChange.send()
        state.scheduleSave()
    }

    // MARK: Sensitive import (passwords & cookies)

    func runSensitiveImport(into state: BrowserState, passwords: Bool, cookies: Bool) async {
        guard let folder = arcFolder, passwords || cookies else { return }
        isWorking = true
        report = ImportReport()
        let accessing = folder.startAccessingSecurityScopedResource()
        defer {
            if accessing { folder.stopAccessingSecurityScopedResource() }
            isWorking = false
            status = "Import finished."
        }

        status = "Waiting for Keychain permission (“Arc Safe Storage”)…"
        let secretResult: Result<Data, Error> = await Task.detached(priority: .userInitiated) {
            Result { try KeychainStore.readGenericPassword(service: "Arc Safe Storage") }
        }.value

        let decryptor: ChromiumDecryptor
        switch secretResult {
        case .success(let secret):
            guard let made = ChromiumDecryptor(safeStoragePassword: secret) else {
                report.errors.append("Couldn’t derive the decryption key from “Arc Safe Storage”.")
                return
            }
            decryptor = made
        case .failure(let error):
            report.errors.append("Couldn’t read “Arc Safe Storage” from the Keychain: \(error.localizedDescription). If you clicked Deny, or the sandbox blocked access, use “Import Passwords CSV…” instead.")
            return
        }

        let profiles = profileDirectories(in: folder, preferred: state.profiles.compactMap { $0.arcProfile })

        if passwords {
            status = "Importing passwords into the Keychain…"
            var saved = 0
            var skipped = 0
            for profile in profiles {
                let file = profile.url.appendingPathComponent("Login Data")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                let outcome = await Task.detached(priority: .userInitiated) {
                    ChromiumProfileData.importPasswords(from: file, decryptor: decryptor)
                }.value
                saved += outcome.saved
                skipped += outcome.skipped
                if let error = outcome.error { report.errors.append("Passwords (\(profile.name)): \(error)") }
            }
            report.imported.append("Passwords: \(saved) saved to your Keychain")
            if skipped > 0 { report.skipped.append("Passwords that couldn’t be decrypted or had no website: \(skipped)") }
        }

        if cookies {
            status = "Importing cookies into each profile’s website data…"
            var imported = 0
            var skipped = 0
            for profile in profiles {
                let candidates = [
                    profile.url.appendingPathComponent("Cookies"),
                    profile.url.appendingPathComponent("Network/Cookies")
                ]
                guard let file = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { continue }
                let stores = state.dataStores(forArcProfile: profile.name)
                guard !stores.isEmpty else {
                    report.skipped.append("Cookies from Arc profile “\(profile.name)”: no matching profile was imported")
                    continue
                }
                let outcome = await Task.detached(priority: .userInitiated) {
                    ChromiumProfileData.readCookies(from: file, decryptor: decryptor)
                }.value
                if let error = outcome.error { report.errors.append("Cookies (\(profile.name)): \(error)") }
                skipped += outcome.skipped
                for store in stores {
                    for cookie in outcome.cookies {
                        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                            store.httpCookieStore.setCookie(cookie) { continuation.resume() }
                        }
                    }
                }
                imported += outcome.cookies.count
            }
            report.imported.append("Cookies: \(imported) imported (open tabs may need a reload)")
            if skipped > 0 { report.skipped.append("Cookies that were expired or couldn’t be decrypted: \(skipped)") }
        }
    }

    // MARK: Passwords CSV (safer alternative)

    func importPasswordsCSV() async {
        let panel = NSOpenPanel()
        panel.title = "Choose a passwords CSV exported from Arc"
        panel.message = "In Arc: Settings › Passwords › ⋯ › Export passwords. Delete the CSV after importing — it contains your passwords in plain text."
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }

        isWorking = true
        report = ImportReport()
        status = "Importing passwords from CSV…"
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
            isWorking = false
            status = "Import finished."
        }

        let outcome = await Task.detached(priority: .userInitiated) { () -> (saved: Int, skipped: Int, error: String?) in
            guard let text = try? String(contentsOf: url, encoding: .utf8) else {
                return (0, 0, "Couldn’t read the file as UTF-8 text.")
            }
            return PasswordCSV.importRows(PasswordCSV.parse(text))
        }.value

        if let error = outcome.error { report.errors.append(error) }
        report.imported.append("Passwords from CSV: \(outcome.saved) saved to your Keychain")
        if outcome.skipped > 0 { report.skipped.append("CSV rows without a website or password: \(outcome.skipped)") }
        report.imported.append("You can now delete the CSV file: \(url.lastPathComponent)")
    }
}

enum PasswordCSV {
    /// RFC 4180-style CSV parser (quoted fields, escaped quotes, embedded newlines).
    static func parse(_ text: String) -> [[String]] {
        // Excel and some password managers start the file with a UTF-8 byte order mark, which
        // would otherwise stick to the first header ("\u{FEFF}url") and hide the url column.
        let text = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let characters = Array(text)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            if inQuotes {
                if character == "\"" {
                    if index + 1 < characters.count && characters[index + 1] == "\"" {
                        field.append("\"")
                        index += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(character)
                }
            } else {
                switch character {
                case "\"":
                    inQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n", "\r\n", "\r":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                default:
                    field.append(character)
                }
            }
            index += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    static func importRows(_ rows: [[String]]) -> (saved: Int, skipped: Int, error: String?) {
        guard let header = rows.first?.map({
            $0.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}"))).lowercased()
        }) else {
            return (0, 0, "The CSV file is empty.")
        }
        func column(_ names: [String]) -> Int? { header.firstIndex { names.contains($0) } }
        guard let urlColumn = column(["url", "origin", "login_uri", "website"]),
              let passwordColumn = column(["password", "login_password"]) else {
            return (0, 0, "The CSV needs “url” and “password” columns (Arc/Chrome export format).")
        }
        let userColumn = column(["username", "login_username", "user", "email"])

        var saved = 0
        var skipped = 0
        var firstError: String?
        for row in rows.dropFirst() {
            guard row.count > max(urlColumn, passwordColumn),
                  let url = URL(string: row[urlColumn]), let host = url.host(),
                  !row[passwordColumn].isEmpty else {
                if !(row.count == 1 && row[0].isEmpty) { skipped += 1 }
                continue
            }
            let account = userColumn.flatMap { $0 < row.count ? row[$0] : nil } ?? ""
            do {
                try KeychainStore.savePassword(server: host, account: account, password: Data(row[passwordColumn].utf8),
                                               secure: url.scheme != "http")
                saved += 1
            } catch {
                skipped += 1
                if firstError == nil { firstError = "Keychain error: \(error.localizedDescription)" }
            }
        }
        return (saved, skipped, firstError)
    }
}
