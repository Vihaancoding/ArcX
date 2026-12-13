import Foundation
import AppKit

/// What a citation needs from a page: read from the page's own metadata (citation_*, Open Graph,
/// JSON-LD, author and date tags), falling back to the tab title and the site's host.
struct PageMetadata: Equatable, Sendable {
    var title: String
    var siteName: String
    var authors: [String]
    var published: Date?
    var url: URL

    /// Runs in WebKit's isolated client world: it reads the page's tags but the page can't see or change it.
    nonisolated static let script = """
    (() => {
      const sel = n => `meta[name="${n}"], meta[property="${n}"]`;
      const one = n => { const e = document.querySelector(sel(n)); return e ? (e.getAttribute('content') || '').trim() : ''; };
      const all = n => Array.from(document.querySelectorAll(sel(n))).map(e => (e.getAttribute('content') || '').trim()).filter(Boolean);
      let ld = {};
      try {
        for (const s of document.querySelectorAll('script[type="application/ld+json"]')) {
          const j = JSON.parse(s.textContent);
          const list = Array.isArray(j) ? j : (j['@graph'] || [j]);
          const hit = list.find(o => o && (o.headline || o.datePublished));
          if (hit) { ld = hit; break; }
        }
      } catch (e) {}
      let authors = all('citation_author');
      if (!authors.length) authors = all('dc.creator');
      if (!authors.length && ld.author) {
        const a = Array.isArray(ld.author) ? ld.author : [ld.author];
        authors = a.map(x => typeof x === 'string' ? x : ((x && x.name) || '')).filter(Boolean);
      }
      if (!authors.length) { const a = one('author'); if (a) authors = [a]; }
      const time = document.querySelector('time[datetime]');
      return JSON.stringify({
        title: one('citation_title') || one('og:title') || ld.headline || document.title || '',
        site: one('og:site_name') || one('application-name') || '',
        authors: authors.slice(0, 10),
        published: one('citation_publication_date') || one('citation_date') || one('article:published_time')
          || ld.datePublished || one('date') || (time ? time.getAttribute('datetime') : '') || ''
      });
    })()
    """

    /// Builds metadata from the script's JSON. Anything missing or unusable falls back sensibly.
    nonisolated static func from(json: String?, url: URL, fallbackTitle: String) -> PageMetadata {
        let root = json.flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let clean = { (value: Any?) -> String in
            ((value as? String) ?? "").replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let host = url.siteHost ?? url.host() ?? ""
        var site = clean(root["site"])
        if site.isEmpty { site = host }
        var title = clean(root["title"])
        if title.isEmpty { title = fallbackTitle.trimmingCharacters(in: .whitespacesAndNewlines) }
        title = stripSiteSuffix(title, site: site)
        if title.isEmpty { title = host }
        var seen = Set<String>()
        let authors = ((root["authors"] as? [Any]) ?? []).map { clean($0) }
            .map { $0.replacingOccurrences(of: "^[Bb]y\\s+", with: "", options: .regularExpression) }
            .filter { !$0.isEmpty && !$0.lowercased().hasPrefix("http") && seen.insert($0.lowercased()).inserted }
        return PageMetadata(title: title, siteName: site, authors: authors,
                            published: parseDate(clean(root["published"])), url: url)
    }

    /// "Story title | BBC News" → "Story title" when the suffix is the site's name.
    nonisolated static func stripSiteSuffix(_ title: String, site: String) -> String {
        guard !site.isEmpty else { return title }
        for separator in [" | ", " - ", " – ", " — ", " · "] {
            guard let range = title.range(of: separator, options: .backwards) else { continue }
            let tail = title[range.upperBound...].trimmingCharacters(in: .whitespaces)
            if tail.caseInsensitiveCompare(site) == .orderedSame {
                return title[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            }
        }
        return title
    }

    /// ISO dates with or without a time ("2024-03-05", "2024-03-05T10:00:00Z", fractional seconds).
    nonisolated static func parseDate(_ text: String) -> Date? {
        guard !text.isEmpty else { return nil }
        let full = ISO8601DateFormatter()
        full.formatOptions = [.withInternetDateTime]
        if let date = full.date(from: text) { return date }
        full.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = full.date(from: text) { return date }
        let day = ISO8601DateFormatter()
        day.formatOptions = [.withFullDate]
        return day.date(from: String(text.prefix(10)))
    }
}

enum CitationStyle: String, CaseIterable, Identifiable, Sendable {
    case mla = "MLA"
    case apa = "APA"
    case harvard = "Harvard"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .mla: return "MLA (9th edition)"
        case .apa: return "APA (7th edition)"
        case .harvard: return "Harvard"
        }
    }

    nonisolated static let defaultsKey = "citationStyle"
    /// The style ⌥⌘C copies: the last one picked from the menu.
    static var last: CitationStyle {
        get { CitationStyle(rawValue: UserDefaults.standard.string(forKey: defaultsKey) ?? "") ?? .mla }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}

/// A web-page citation in MLA 9, APA 7 or Harvard (Cite Them Right). Kept as runs so the page or
/// site name can be pasted in italics; `plain` is the same text without formatting.
struct Citation: Equatable {
    struct Run: Equatable {
        var text: String
        var italic: Bool
    }

    var runs: [Run]
    var plain: String { runs.map(\.text).joined() }

    struct Name: Equatable {
        var first: String
        var last: String
        /// One word ("Reuters"), or written by the page as an organisation: printed as is.
        var isOrganisation: Bool { first.isEmpty }
    }

    nonisolated static func name(_ raw: String) -> Name {
        let text = raw.trimmingCharacters(in: .whitespaces)
        if let comma = text.firstIndex(of: ",") {
            let last = text[..<comma].trimmingCharacters(in: .whitespaces)
            let first = text[text.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if !last.isEmpty, !first.isEmpty { return Name(first: first, last: last) }
        }
        let parts = text.split(separator: " ").map(String.init)
        guard parts.count >= 2, parts.count <= 4 else { return Name(first: "", last: text) }
        return Name(first: parts.dropLast().joined(separator: " "), last: parts[parts.count - 1])
    }

    /// "Mary Jane" → "M. J." (APA) or "M.J." (Harvard). Hyphenated names keep the hyphen.
    nonisolated static func initials(_ first: String, spaced: Bool) -> String {
        first.split(separator: " ").map { word in
            word.split(separator: "-").compactMap { $0.first.map { "\($0.uppercased())." } }.joined(separator: "-")
        }.joined(separator: spaced ? " " : "")
    }

    nonisolated static func make(_ page: PageMetadata, style: CitationStyle, accessed: Date,
                                 calendar: Calendar = Calendar(identifier: .gregorian)) -> Citation {
        switch style {
        case .mla: return mla(page, accessed: accessed, calendar: calendar)
        case .apa: return apa(page, calendar: calendar)
        case .harvard: return harvard(page, accessed: accessed, calendar: calendar)
        }
    }

    // MARK: Styles

    private nonisolated static func mla(_ page: PageMetadata, accessed: Date, calendar: Calendar) -> Citation {
        let names = page.authors.map(name)
        var author = ""
        if let first = names.first {
            let lead = first.isOrganisation ? first.last : "\(first.last), \(first.first)"
            switch names.count {
            case 1: author = lead
            case 2:
                let second = names[1]
                author = "\(lead), and " + (second.isOrganisation ? second.last : "\(second.first) \(second.last)")
            default: author = "\(lead), et al"
            }
        }
        // An organisation that is also the site is named once, as the site.
        if names.count == 1, names[0].isOrganisation, names[0].last.caseInsensitiveCompare(page.siteName) == .orderedSame {
            author = ""
        }
        var runs: [Run] = []
        if !author.isEmpty { runs.append(Run(text: closed(author) + " ", italic: false)) }
        runs.append(Run(text: "\u{201C}\(closed(page.title))\u{201D} ", italic: false))
        var tail: [String] = []
        if page.siteName.caseInsensitiveCompare(page.title) != .orderedSame {
            runs.append(Run(text: page.siteName, italic: true))
            runs.append(Run(text: ", ", italic: false))
        }
        if let date = page.published { tail.append(mlaDate(date, calendar: calendar)) }
        tail.append(displayURL(page.url))
        runs.append(Run(text: tail.joined(separator: ", ") + ". Accessed \(mlaDate(accessed, calendar: calendar)).", italic: false))
        return Citation(runs: merge(runs))
    }

    private nonisolated static func apa(_ page: PageMetadata, calendar: Calendar) -> Citation {
        let names = page.authors.prefix(20).map(name).map { n in
            n.isOrganisation ? n.last : "\(n.last), \(initials(n.first, spaced: true))"
        }
        var author = ""
        switch names.count {
        case 0: break
        case 1: author = names[0]
        case 2: author = "\(names[0]), & \(names[1])"
        default: author = names.dropLast().joined(separator: ", ") + ", & " + names[names.count - 1]
        }
        let date: String
        if let published = page.published {
            let parts = calendar.dateComponents([.year, .month, .day], from: published)
            date = "(\(parts.year ?? 0), \(fullMonths[(parts.month ?? 1) - 1]) \(parts.day ?? 1))."
        } else {
            date = "(n.d.)."
        }
        var runs: [Run] = []
        if author.isEmpty {
            runs.append(Run(text: closed(page.title), italic: true))
            runs.append(Run(text: " \(date) ", italic: false))
        } else {
            runs.append(Run(text: "\(closed(author)) \(date) ", italic: false))
            runs.append(Run(text: closed(page.title), italic: true))
            runs.append(Run(text: " ", italic: false))
        }
        if page.siteName.caseInsensitiveCompare(author.trimmingCharacters(in: CharacterSet(charactersIn: "."))) != .orderedSame {
            runs.append(Run(text: closed(page.siteName) + " ", italic: false))
        }
        runs.append(Run(text: page.url.absoluteString, italic: false))
        return Citation(runs: merge(runs))
    }

    private nonisolated static func harvard(_ page: PageMetadata, accessed: Date, calendar: Calendar) -> Citation {
        let names = page.authors.map(name).map { n in
            n.isOrganisation ? n.last : "\(n.last), \(initials(n.first, spaced: false))"
        }
        var author: String
        switch names.count {
        case 0: author = page.siteName
        case 1: author = names[0]
        case 2: author = "\(names[0]) and \(names[1])"
        case 3: author = "\(names[0]), \(names[1]) and \(names[2])"
        default: author = "\(names[0]) et al."
        }
        let year = page.published.map { "(\(calendar.component(.year, from: $0)))" } ?? "(no date)"
        let parts = calendar.dateComponents([.year, .month, .day], from: accessed)
        let accessedText = "\(parts.day ?? 1) \(fullMonths[(parts.month ?? 1) - 1]) \(parts.year ?? 0)"
        var runs: [Run] = []
        if author.isEmpty {
            runs.append(Run(text: page.title, italic: true))
            runs.append(Run(text: " \(year). ", italic: false))
        } else {
            runs.append(Run(text: "\(author) \(year) ", italic: false))
            runs.append(Run(text: page.title, italic: true))
            runs.append(Run(text: ". ", italic: false))
        }
        runs.append(Run(text: "Available at: \(page.url.absoluteString) (Accessed: \(accessedText)).", italic: false))
        return Citation(runs: merge(runs))
    }

    // MARK: Helpers

    nonisolated static let fullMonths = ["January", "February", "March", "April", "May", "June", "July",
                                         "August", "September", "October", "November", "December"]
    nonisolated static let mlaMonths = ["Jan.", "Feb.", "Mar.", "Apr.", "May", "June", "July",
                                        "Aug.", "Sept.", "Oct.", "Nov.", "Dec."]

    nonisolated static func mlaDate(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(parts.day ?? 1) \(mlaMonths[(parts.month ?? 1) - 1]) \(parts.year ?? 0)"
    }

    /// MLA leaves out the scheme: "www.bbc.co.uk/news/123".
    nonisolated static func displayURL(_ url: URL) -> String {
        var text = url.absoluteString
        for scheme in ["https://", "http://"] where text.lowercased().hasPrefix(scheme) {
            text.removeFirst(scheme.count)
        }
        if text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// Ends the text with a full stop unless it already ends a sentence.
    nonisolated static func closed(_ text: String) -> String {
        guard let last = text.last else { return text }
        return ".?!".contains(last) ? text : text + "."
    }

    /// Joins neighbouring runs with the same formatting.
    private nonisolated static func merge(_ runs: [Run]) -> [Run] {
        var out: [Run] = []
        for run in runs where !run.text.isEmpty {
            if let last = out.last, last.italic == run.italic { out[out.count - 1].text += run.text } else { out.append(run) }
        }
        return out
    }

    /// Rich text for the pasteboard, so Pages, Word and Google Docs keep the italics.
    func rtfData() -> Data? {
        let base = NSFont(name: "Times New Roman", size: 12) ?? NSFont.systemFont(ofSize: 12)
        let italic = NSFontManager.shared.convert(base, toHaveTrait: .italicFontMask)
        let text = NSMutableAttributedString()
        for run in runs {
            text.append(NSAttributedString(string: run.text, attributes: [.font: run.italic ? italic : base]))
        }
        return try? text.data(from: NSRange(location: 0, length: text.length),
                              documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }
}
