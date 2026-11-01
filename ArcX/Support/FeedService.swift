import Foundation

// MARK: - Parsing

struct ParsedFeed: Equatable {
    var title: String?
    var items: [ParsedItem]
}

struct ParsedItem: Equatable {
    var id: String
    var title: String
    var link: URL
    var date: Date?
}

/// Reads RSS 2.0, RSS 1.0 (RDF) and Atom. It only reads what the feed says: a missing date stays
/// missing and a missing title falls back to the link, nothing is invented.
final class FeedParser: NSObject, XMLParserDelegate {
    private var feedTitle: String?
    private var items: [ParsedItem] = []
    private var root: String?
    private var path: [String] = []
    private var text = ""
    private var inItem = false
    private var title = "", link = "", atomLink = "", guid = "", date = ""

    /// Nil when `data` is not a feed.
    static func parse(_ data: Data) -> ParsedFeed? {
        let delegate = FeedParser()
        let parser = XMLParser(data: data)
        parser.shouldResolveExternalEntities = false
        parser.delegate = delegate
        _ = parser.parse()
        guard let root = delegate.root, ["rss", "feed", "rdf:rdf"].contains(root) else { return nil }
        return ParsedFeed(title: delegate.feedTitle, items: delegate.items)
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let name = elementName.lowercased()
        if root == nil { root = name }
        path.append(name)
        text = ""
        if name == "item" || name == "entry" {
            inItem = true
            title = ""; link = ""; atomLink = ""; guid = ""; date = ""
        } else if inItem, name == "link", let href = attributeDict["href"] {
            let rel = attributeDict["rel"]
            if rel == nil || rel == "alternate" { atomLink = href }
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        text += String(decoding: CDATABlock, as: UTF8.self)
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.lowercased()
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { if !path.isEmpty { path.removeLast() } }
        if inItem {
            switch name {
            case "title": title = value
            case "link": if !value.isEmpty { link = value }
            case "guid", "id": guid = value
            case "pubdate", "published", "dc:date": if !value.isEmpty { date = value }
            case "updated": if date.isEmpty { date = value }
            case "item", "entry": finishItem()
            default: break
            }
        } else if name == "title", feedTitle == nil, path.count <= 3, !value.isEmpty {
            feedTitle = Self.plain(value)
        }
    }

    private func finishItem() {
        inItem = false
        let address = atomLink.isEmpty ? link : atomLink
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host() != nil else { return }
        let cleaned = Self.plain(title)
        items.append(ParsedItem(id: guid.isEmpty ? url.absoluteString : guid,
                                title: cleaned.isEmpty ? (url.host() ?? url.absoluteString) : cleaned,
                                link: url, date: FeedDates.parse(date)))
    }

    /// Titles sometimes carry markup or entities: show the words.
    static func plain(_ value: String) -> String {
        value.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum FeedDates {
    static func parse(_ value: String) -> Date? {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        for format in ["EEE, dd MMM yyyy HH:mm:ss Z", "EEE, dd MMM yyyy HH:mm:ss zzz", "dd MMM yyyy HH:mm:ss Z",
                       "EEE, dd MMM yyyy HH:mm Z", "yyyy-MM-dd'T'HH:mm:ssZ", "yyyy-MM-dd"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }
}

// MARK: - Fetching

/// Fetches the feeds the user added, no more often than needed: a cached result is reused for
/// `staleAfter`, a failure is remembered (and retried after the same wait, or on a manual refresh
/// after `manualCooldown`). Requests carry no cookies and nothing about the browsing session.
@MainActor
final class FeedService: ObservableObject {
    nonisolated static let staleAfter: TimeInterval = 30 * 60
    nonisolated static let manualCooldown: TimeInterval = 60
    nonisolated static let maxBytes = 2_000_000

    enum FetchError: LocalizedError {
        case http(Int), tooLarge, notAFeed
        var errorDescription: String? {
            switch self {
            case .http(let code): return "The server answered \(code)."
            case .tooLarge: return "The feed is larger than 2 MB."
            case .notAFeed: return "That address isn't an RSS or Atom feed."
            }
        }
    }

    @Published private(set) var loading: Set<UUID> = []

    /// Replaced in tests.
    var fetch: (URL) async throws -> Data = { url in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        var request = URLRequest(url: url)
        request.setValue("application/rss+xml, application/atom+xml, application/xml, text/xml;q=0.9", forHTTPHeaderField: "Accept")
        request.setValue("ArcX", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: configuration).data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw FetchError.http(http.statusCode)
        }
        guard data.count <= FeedService.maxBytes else { throw FetchError.tooLarge }
        return data
    }

    /// Whether a refresh is due: never fetched, or older than the wait (shorter for a manual one).
    nonisolated static func isDue(_ cache: FeedCacheEntry?, force: Bool, now: Date) -> Bool {
        guard let cache else { return true }
        return now.timeIntervalSince(cache.fetchedAt) >= (force ? manualCooldown : staleAfter)
    }

    /// Refreshes the feeds that are due. Called when the briefing opens, never on a timer.
    func refreshDue(store: WorkspaceStore, force: Bool = false, now: Date = Date()) {
        for feed in store.data.feeds where Self.isDue(store.cache(for: feed), force: force, now: now) {
            refresh(feed, store: store)
        }
    }

    func refresh(_ feed: FeedSource, store: WorkspaceStore) {
        guard !loading.contains(feed.id) else { return }
        loading.insert(feed.id)
        let fetch = self.fetch
        Task { [weak self, weak store] in
            let result: Result<ParsedFeed, Error>
            do {
                let data = try await fetch(feed.url)
                let parsed = await Task.detached { FeedParser.parse(data) }.value
                if let parsed { result = .success(parsed) } else { result = .failure(FetchError.notAFeed) }
            } catch {
                result = .failure(error)
            }
            guard let self, let store else { return }
            self.loading.remove(feed.id)
            let name = feed.displayName
            switch result {
            case .success(let parsed):
                let items = parsed.items.prefix(30).map {
                    FeedItem(id: $0.id, title: $0.title, link: $0.link, published: $0.date, feedID: feed.id,
                             source: parsed.title ?? name)
                }
                store.updateFeed(feed, title: parsed.title, cache: FeedCacheEntry(items: Array(items), fetchedAt: Date(), error: nil))
            case .failure(let error):
                let previous = store.cache(for: feed)?.items ?? []
                store.updateFeed(feed, title: nil, cache: FeedCacheEntry(items: previous, fetchedAt: Date(),
                                                                          error: error.localizedDescription))
            }
        }
    }
}
