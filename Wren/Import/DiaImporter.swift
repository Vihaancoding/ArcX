import AppKit
import WebKit
import UniformTypeIdentifiers

/// File › Import from Dia. Dia (The Browser Company) is built on Chromium, so its profile folders
/// hold the standard Chromium `Bookmarks`, `History`, `Login Data` and `Cookies` files, read here
/// with the same code as the Arc importer. Reads only inside the folder the user grants.
@MainActor
final class DiaImporter: ObservableObject {
    /// Where Dia is expected to keep its data. Not verified against every Dia version, so the
    /// open panel says so and the user can pick another folder.
    nonisolated static let expectedFolder = "Library/Application Support/Dia"
    nonisolated static let keychainItem = "Dia Safe Storage"

    nonisolated static let notImportable = [
        "Spaces and open tabs — Dia keeps them in Chromium’s binary session files, which have no documented format, so Wren doesn’t read them.",
        "Extensions — add each one again in Settings › Extensions.",
        "Dia’s assistant, Skills and chat history — Dia-only features with no Wren equivalent.",
    ]

    /// One Chromium profile folder inside `User Data`.
    struct SourceProfile: Identifiable, Equatable {
        /// The folder name ("Default", "Profile 1").
        let folder: String
        /// The name Dia shows, from the profile's `Preferences`, or the folder name.
        let displayName: String
        let url: URL
        var id: String { folder }
    }

    enum FolderError: LocalizedError, Equatable {
        case missing
        case notDia

        var errorDescription: String? {
            switch self {
            case .missing:
                return "That folder doesn’t exist or Wren can’t read it."
            case .notDia:
                return "That folder doesn’t look like Dia’s data folder (no “User Data” folder with a profile in it). Choose ~/Library/Application Support/Dia."
            }
        }
    }

    @Published var diaFolder: URL?
    @Published var profiles: [SourceProfile] = []
    @Published var selectedProfiles: Set<String> = []
    @Published var isWorking = false
    @Published var status: String?
    @Published var report = ImportReport()

    @Published var includeBookmarks = true
    @Published var includeHistory = true

    /// The profile folders in a Dia data folder, or why it isn't one.
    nonisolated static func inspect(folder: URL) -> Result<[SourceProfile], FolderError> {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .failure(.missing)
        }
        let userData = folder.appendingPathComponent("User Data", isDirectory: true)
        let found = ChromiumProfileData.profileDirectories(in: userData, preferred: [])
        guard !found.isEmpty else { return .failure(.notDia) }
        return .success(found.map { SourceProfile(folder: $0.name, displayName: displayName(of: $0.url) ?? $0.name, url: $0.url) })
    }

    /// `profile.name` from a profile's `Preferences` JSON, when it has one.
    nonisolated static func displayName(of profileFolder: URL) -> String? {
        guard let data = try? Data(contentsOf: profileFolder.appendingPathComponent("Preferences")),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let name = profile["name"] as? String else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private var chosenProfiles: [SourceProfile] {
        profiles.filter { selectedProfiles.contains($0.folder) }
    }

    // MARK: Folder selection

    func chooseDiaFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Dia’s data folder"
        panel.message = "Dia usually keeps its data in ~/Library/Application Support/Dia. If it isn’t there, find the folder that contains “User Data”. Wren only reads files inside the folder you choose."
        panel.prompt = "Use This Folder"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = ArcImporter.realHomeDirectory.appendingPathComponent(Self.expectedFolder, isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        switch Self.inspect(folder: url) {
        case .success(let found):
            diaFolder = url
            profiles = found
            selectedProfiles = Set(found.map(\.folder))
            status = nil
        case .failure(let error):
            diaFolder = nil
            profiles = []
            selectedProfiles = []
            status = error.localizedDescription
        }
    }

    // MARK: Bookmarks and history

    func runStandardImport(into state: BrowserState) async {
        guard let folder = diaFolder else { return }
        isWorking = true
        report = ImportReport()
        let accessing = folder.startAccessingSecurityScopedResource()
        defer {
            if accessing { folder.stopAccessingSecurityScopedResource() }
            isWorking = false
            status = "Import finished."
        }
        // Everything goes into the profile of the Space you are in.
        let profileID = state.currentProfileID ?? state.profiles.first?.id

        if includeBookmarks {
            status = "Reading bookmarks…"
            var total: [Bookmark] = []
            for profile in chosenProfiles {
                let file = profile.url.appendingPathComponent("Bookmarks")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                do {
                    let items = try await Task.detached(priority: .userInitiated) {
                        try ChromiumProfileData.readBookmarks(at: file)
                    }.value
                    total += items
                } catch {
                    report.errors.append("Bookmarks (\(profile.displayName)): \(error.localizedDescription)")
                }
            }
            let added = state.addBookmarks(total)
            report.imported.append("Bookmarks: \(added) added (\(total.count - added) duplicates skipped)")
        }

        if includeHistory {
            status = "Reading history (copying the database first, since Dia may be running)…"
            var entries: [HistoryEntry] = []
            for profile in chosenProfiles {
                let file = profile.url.appendingPathComponent("History")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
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
                    report.errors.append("History (\(profile.displayName)): \(error.localizedDescription)")
                }
            }
            let added = state.mergeHistory(entries)
            report.imported.append("History: \(added) entries added")
        }

        report.skipped.append("Spaces and open tabs: not imported (Dia’s session files have no documented format)")
        state.saveNow(synchronously: false)
    }

    // MARK: Passwords and cookies (optional, sensitive)

    func runSensitiveImport(into state: BrowserState, passwords: Bool, cookies: Bool) async {
        guard let folder = diaFolder, passwords || cookies else { return }
        isWorking = true
        report = ImportReport()
        let accessing = folder.startAccessingSecurityScopedResource()
        defer {
            if accessing { folder.stopAccessingSecurityScopedResource() }
            isWorking = false
            status = "Import finished."
        }

        status = "Waiting for Keychain permission (“\(Self.keychainItem)”)…"
        let secretResult: Result<Data, Error> = await Task.detached(priority: .userInitiated) {
            Result { try KeychainStore.readGenericPassword(service: DiaImporter.keychainItem) }
        }.value

        let decryptor: ChromiumDecryptor
        switch secretResult {
        case .success(let secret):
            guard let made = ChromiumDecryptor(safeStoragePassword: secret) else {
                report.errors.append("Couldn’t derive the decryption key from “\(Self.keychainItem)”.")
                return
            }
            decryptor = made
        case .failure(let error):
            report.errors.append("Couldn’t read “\(Self.keychainItem)” from the Keychain: \(error.localizedDescription). If you clicked Deny, or macOS refused access to a sandboxed app, export your passwords from Dia as CSV and use “Import Passwords CSV…” instead.")
            return
        }

        if passwords {
            status = "Importing passwords into the Keychain…"
            var saved = 0
            var skipped = 0
            for profile in chosenProfiles {
                let file = profile.url.appendingPathComponent("Login Data")
                guard FileManager.default.fileExists(atPath: file.path) else { continue }
                let outcome = await Task.detached(priority: .userInitiated) {
                    ChromiumProfileData.importPasswords(from: file, decryptor: decryptor)
                }.value
                saved += outcome.saved
                skipped += outcome.skipped
                if let error = outcome.error { report.errors.append("Passwords (\(profile.displayName)): \(error)") }
            }
            report.imported.append("Passwords: \(saved) saved to your Keychain")
            if skipped > 0 { report.skipped.append("Passwords that couldn’t be decrypted or had no website: \(skipped)") }
        }

        if cookies {
            status = "Importing cookies into this Space’s profile…"
            guard let store = state.currentProfile?.dataStore ?? state.profiles.first?.dataStore else {
                report.errors.append("Cookies: there is no Wren profile to import them into.")
                return
            }
            var imported = 0
            var skipped = 0
            for profile in chosenProfiles {
                let candidates = [
                    profile.url.appendingPathComponent("Cookies"),
                    profile.url.appendingPathComponent("Network/Cookies")
                ]
                guard let file = candidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) else { continue }
                let outcome = await Task.detached(priority: .userInitiated) {
                    ChromiumProfileData.readCookies(from: file, decryptor: decryptor)
                }.value
                if let error = outcome.error { report.errors.append("Cookies (\(profile.displayName)): \(error)") }
                skipped += outcome.skipped
                for cookie in outcome.cookies {
                    await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                        store.httpCookieStore.setCookie(cookie) { continuation.resume() }
                    }
                }
                imported += outcome.cookies.count
            }
            report.imported.append("Cookies: \(imported) imported into this Space’s profile (open tabs may need a reload)")
            if skipped > 0 { report.skipped.append("Cookies that were expired or couldn’t be decrypted: \(skipped)") }
        }
    }

    // MARK: Passwords CSV (safer alternative)

    func importPasswordsCSV() async {
        let panel = NSOpenPanel()
        panel.title = "Choose a passwords CSV exported from Dia"
        panel.message = "Export your passwords from Dia’s settings as a CSV file. Delete the CSV after importing — it contains your passwords in plain text."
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
