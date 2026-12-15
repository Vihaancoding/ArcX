import AppKit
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
        "Website logins and cookies: they live inside ArcX’s own sandbox, which Wren can’t read. Sign in to your sites again.",
        "Saved passwords: they sit in a Keychain item only ArcX can open. Wren can read a passwords CSV if you export one from ArcX.",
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
            for oldProfile in session.profiles ?? [] {
                profileMap[oldProfile.id] = state.profiles.first {
                    $0.name.caseInsensitiveCompare(oldProfile.name) == .orderedSame
                } ?? state.addProfile(name: oldProfile.name)
            }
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

    /// A tab copied from ArcX gets a new identity and no saved WebKit page state, which belonged
    /// to the old app's web views.
    private nonisolated static func fresh(_ record: TabRecord) -> TabRecord {
        var copy = record
        copy.id = UUID()
        copy.interactionState = nil
        return copy
    }
}
