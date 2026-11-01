import Foundation

// MARK: - Records

/// A page saved on purpose for later. Only pages the user saved ever appear here.
struct ReadingItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String
    var savedAt: Date
    var completedAt: Date?
    var profileID: UUID?

    var source: String { PageIdentity.displayHost(url) }
    var isCompleted: Bool { completedAt != nil }
}

/// A short note linked to a page by its normalized address.
struct PageNote: Codable, Identifiable, Equatable {
    var id = UUID()
    var key: String
    var url: URL
    var pageTitle: String
    var text: String
    var createdAt: Date
    var updatedAt: Date
    var profileID: UUID?
}

/// Something captured quickly: a note, a task, a priority or a link.
struct CaptureItem: Codable, Identifiable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case note, task, priority, link

        var label: String {
            switch self {
            case .note: return "Note"
            case .task: return "Task"
            case .priority: return "Priority"
            case .link: return "Link"
            }
        }

        var symbol: String {
            switch self {
            case .note: return "note.text"
            case .task: return "checkmark.circle"
            case .priority: return "flag"
            case .link: return "link"
            }
        }
    }

    var id = UUID()
    var kind: Kind
    var text: String
    var url: URL?
    var createdAt: Date
    var doneAt: Date?
    var profileID: UUID?

    var isDone: Bool { doneAt != nil }
}

/// A named group of tabs that can be reopened later.
struct SavedSession: Codable, Identifiable, Equatable {
    struct Entry: Codable, Hashable {
        var url: URL
        var title: String
        var spaceName: String
        var spaceID: UUID?
        var pinned: Bool
    }

    var id = UUID()
    var name: String
    var savedAt: Date
    var profileID: UUID?
    var entries: [Entry]
}

/// An RSS or Atom feed the user added.
struct FeedSource: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var title: String?

    var displayName: String { title?.isEmpty == false ? title! : PageIdentity.displayHost(url) }
}

struct FeedItem: Codable, Identifiable, Equatable {
    var id: String
    var title: String
    var link: URL
    var published: Date?
    var feedID: UUID
    var source: String
}

struct FeedCacheEntry: Codable, Equatable {
    var items: [FeedItem]
    var fetchedAt: Date
    /// The last failure, kept next to the last good items so a bad refresh doesn't empty the feed.
    var error: String?
}

struct WorkspaceData: Codable, Equatable {
    var reading: [ReadingItem] = []
    var notes: [PageNote] = []
    var captures: [CaptureItem] = []
    var sessions: [SavedSession] = []
    var feeds: [FeedSource] = []
    var feedCache: [String: FeedCacheEntry] = [:]
}

// MARK: - Page identity

enum PageIdentity {
    /// Query parameters that only track where a visitor came from.
    nonisolated private static let trackingPrefixes = ["utm_", "mc_", "pk_"]
    nonisolated private static let trackingNames: Set<String> = ["fbclid", "gclid", "msclkid", "igshid", "ref_src"]

    /// A page's identity: scheme-insensitive (http and https are one page), no "www.", no
    /// fragment, no trailing slash and no tracking parameters. Nil for addresses that aren't pages.
    nonisolated static func key(_ url: URL?) -> String? {
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              var host = parts.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        var path = parts.percentEncodedPath
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        if path == "/" { path = "" }
        let items = (parts.queryItems ?? []).filter { item in
            let name = item.name.lowercased()
            return !trackingNames.contains(name) && !trackingPrefixes.contains { name.hasPrefix($0) }
        }
        parts.queryItems = items.isEmpty ? nil : items
        var result = host
        if let port = parts.port { result += ":\(port)" }
        result += path
        if let query = parts.percentEncodedQuery, !query.isEmpty { result += "?" + query }
        return result
    }

    nonisolated static func displayHost(_ url: URL) -> String {
        guard let host = url.host(), !host.isEmpty else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

// MARK: - Store

/// Reading queue, page notes, captures, saved sessions and feeds. One small JSON file on this
/// Mac; nothing here is ever sent anywhere.
@MainActor
final class WorkspaceStore: ObservableObject {
    @Published private(set) var data: WorkspaceData
    private let fileURL: URL?
    private var saveItem: DispatchWorkItem?
    private static let queue = DispatchQueue(label: "arcx.workspace", qos: .utility)

    /// `fileURL` nil keeps everything in memory (unit tests, previews).
    init(fileURL: URL?) {
        self.fileURL = fileURL
        if let fileURL, let bytes = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder.workspace.decode(WorkspaceData.self, from: bytes) {
            data = loaded
        } else {
            data = WorkspaceData()
        }
    }

    // MARK: Reading queue

    /// Saves a page. A page already in the queue isn't added twice: it is returned as it is.
    @discardableResult
    func addReading(url: URL, title: String, profileID: UUID?, now: Date = Date()) -> ReadingItem? {
        guard let key = PageIdentity.key(url) else { return nil }
        if let existing = data.reading.first(where: { $0.profileID == profileID && PageIdentity.key($0.url) == key }) {
            return existing
        }
        let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let item = ReadingItem(url: url, title: clean.isEmpty ? PageIdentity.displayHost(url) : clean,
                               savedAt: now, profileID: profileID)
        data.reading.insert(item, at: 0)
        changed()
        return item
    }

    func setCompleted(_ item: ReadingItem, _ completed: Bool, now: Date = Date()) {
        guard let index = data.reading.firstIndex(where: { $0.id == item.id }) else { return }
        data.reading[index].completedAt = completed ? now : nil
        changed()
    }

    func removeReading(_ item: ReadingItem) {
        data.reading.removeAll { $0.id == item.id }
        changed()
    }

    /// Unread first (newest first), then completed. A query matches title and address.
    func readingQueue(profileID: UUID?, query: String = "") -> [ReadingItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mine = data.reading.filter { $0.profileID == profileID }
        let matching = needle.isEmpty ? mine : mine.filter {
            $0.title.lowercased().contains(needle) || $0.url.absoluteString.lowercased().contains(needle)
        }
        return matching.filter { !$0.isCompleted }.sorted { $0.savedAt > $1.savedAt }
            + matching.filter(\.isCompleted).sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    // MARK: Notes

    func notes(forPage url: URL?, profileID: UUID?) -> [PageNote] {
        guard let key = PageIdentity.key(url) else { return [] }
        return data.notes.filter { $0.key == key && $0.profileID == profileID }.sorted { $0.updatedAt > $1.updatedAt }
    }

    func searchNotes(_ query: String, profileID: UUID?, limit: Int = 20) -> [PageNote] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mine = data.notes.filter { $0.profileID == profileID }.sorted { $0.updatedAt > $1.updatedAt }
        let matching = needle.isEmpty ? mine : mine.filter {
            $0.text.lowercased().contains(needle) || $0.pageTitle.lowercased().contains(needle)
                || $0.url.absoluteString.lowercased().contains(needle)
        }
        return Array(matching.prefix(limit))
    }

    /// Creates a note (`id` nil) or updates one. An emptied note is deleted instead of kept blank.
    @discardableResult
    func saveNote(id: UUID?, url: URL, pageTitle: String, text: String, profileID: UUID?, now: Date = Date()) -> PageNote? {
        guard let key = PageIdentity.key(url) else { return nil }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id, let index = data.notes.firstIndex(where: { $0.id == id }) {
            if body.isEmpty {
                data.notes.remove(at: index)
                changed()
                return nil
            }
            data.notes[index].text = body
            data.notes[index].updatedAt = now
            changed()
            return data.notes[index]
        }
        guard !body.isEmpty else { return nil }
        let note = PageNote(key: key, url: url, pageTitle: pageTitle, text: body, createdAt: now, updatedAt: now,
                            profileID: profileID)
        data.notes.insert(note, at: 0)
        changed()
        return note
    }

    func deleteNote(_ note: PageNote) {
        data.notes.removeAll { $0.id == note.id }
        changed()
    }

    // MARK: Captures

    @discardableResult
    func capture(_ kind: CaptureItem.Kind, text: String, url: URL? = nil, profileID: UUID?, now: Date = Date()) -> CaptureItem? {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty || url != nil else { return nil }
        let item = CaptureItem(kind: kind, text: body.isEmpty ? (url?.absoluteString ?? "") : body, url: url,
                               createdAt: now, profileID: profileID)
        data.captures.insert(item, at: 0)
        changed()
        return item
    }

    func setDone(_ item: CaptureItem, _ done: Bool, now: Date = Date()) {
        guard let index = data.captures.firstIndex(where: { $0.id == item.id }) else { return }
        data.captures[index].doneAt = done ? now : nil
        changed()
    }

    func removeCapture(_ item: CaptureItem) {
        data.captures.removeAll { $0.id == item.id }
        changed()
    }

    func captures(profileID: UUID?, query: String = "") -> [CaptureItem] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mine = data.captures.filter { $0.profileID == profileID }
        return needle.isEmpty ? mine : mine.filter { $0.text.lowercased().contains(needle) }
    }

    /// The open priorities, oldest first, at most `limit`: "today's one to three priorities".
    func priorities(profileID: UUID?, limit: Int = 3) -> [CaptureItem] {
        let open = data.captures.filter { $0.profileID == profileID && $0.kind == .priority && !$0.isDone }
        return Array(open.sorted { $0.createdAt < $1.createdAt }.prefix(limit))
    }

    func openTasks(profileID: UUID?) -> [CaptureItem] {
        data.captures.filter { $0.profileID == profileID && $0.kind == .task && !$0.isDone }
    }

    // MARK: Sessions

    @discardableResult
    func saveSession(name: String, entries: [SavedSession.Entry], profileID: UUID?, now: Date = Date()) -> SavedSession? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !entries.isEmpty else { return nil }
        let session = SavedSession(name: clean, savedAt: now, profileID: profileID, entries: entries)
        data.sessions.insert(session, at: 0)
        changed()
        return session
    }

    func deleteSession(_ session: SavedSession) {
        data.sessions.removeAll { $0.id == session.id }
        changed()
    }

    func sessions(profileID: UUID?) -> [SavedSession] {
        data.sessions.filter { $0.profileID == profileID }
    }

    // MARK: Feeds

    @discardableResult
    func addFeed(_ url: URL) -> FeedSource? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host() != nil,
              !data.feeds.contains(where: { $0.url == url }) else { return nil }
        let feed = FeedSource(url: url)
        data.feeds.append(feed)
        changed()
        return feed
    }

    func removeFeed(_ feed: FeedSource) {
        data.feeds.removeAll { $0.id == feed.id }
        data.feedCache[feed.id.uuidString] = nil
        changed()
    }

    func updateFeed(_ feed: FeedSource, title: String?, cache: FeedCacheEntry) {
        guard let index = data.feeds.firstIndex(where: { $0.id == feed.id }) else { return }
        if let title, !title.isEmpty { data.feeds[index].title = title }
        data.feedCache[feed.id.uuidString] = cache
        changed()
    }

    func cache(for feed: FeedSource) -> FeedCacheEntry? { data.feedCache[feed.id.uuidString] }

    /// Newest first across every feed, items without a date last.
    func feedItems(limit: Int = 30) -> [FeedItem] {
        let all = data.feeds.flatMap { data.feedCache[$0.id.uuidString]?.items ?? [] }
        return Array(all.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }.prefix(limit))
    }

    // MARK: Saving

    private func changed() {
        guard fileURL != nil else { return }
        saveItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.flush() }
        }
        saveItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: item)
    }

    /// Writes now (and at quit). The encode happens here, the write on a background queue.
    func flush() {
        saveItem?.cancel()
        saveItem = nil
        guard let fileURL, let bytes = try? JSONEncoder.workspace.encode(data) else { return }
        Self.queue.sync { try? bytes.write(to: fileURL, options: .atomic) }
    }
}

extension JSONEncoder {
    nonisolated static var workspace: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

extension JSONDecoder {
    nonisolated static var workspace: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
