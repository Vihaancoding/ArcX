import AppKit

// Copy Citation: MLA 9, APA 7 and Harvard (Cite Them Right). The page is read once with one
// `evaluateJavaScript`; everything else here is pure and tested without a page.

enum CitationStyle: String, CaseIterable, Identifiable {
    case mla9, apa7, harvard

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mla9: return "MLA 9"
        case .apa7: return "APA 7"
        case .harvard: return "Harvard"
        }
    }

    static let defaultsKey = "citationStyle"

    /// The style used last (MLA 9 until another is chosen).
    static func saved(in defaults: UserDefaults) -> CitationStyle {
        CitationStyle(rawValue: defaults.string(forKey: defaultsKey) ?? "") ?? .mla9
    }

    func save(to defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.defaultsKey)
    }
}

/// A publication date, as precise as the page says: a year, a month or a day.
struct CitationDate: Equatable {
    var year: Int
    var month: Int?
    var day: Int?

    /// "2024-03-05T10:00:00Z", "2024-03-05", "2024/03", "2024", "March 5, 2024", "5 March 2024".
    static func parse(_ raw: String) -> CitationDate? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let pattern = #"^(\d{4})(?:[-/.](\d{1,2})(?:[-/.](\d{1,2}))?)?"#
        if let regex = try? NSRegularExpression(pattern: pattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
            func group(_ index: Int) -> Int? {
                guard let range = Range(match.range(at: index), in: text) else { return nil }
                return Int(text[range])
            }
            guard let year = group(1), (1000...3000).contains(year) else { return nil }
            var date = CitationDate(year: year)
            if let month = group(2), (1...12).contains(month) {
                date.month = month
                if let day = group(3), (1...31).contains(day) { date.day = day }
            }
            return date
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        for format in ["MMMM d, yyyy", "MMM d, yyyy", "d MMMM yyyy", "d MMM yyyy", "MMMM yyyy"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: "UTC")!
                let parts = calendar.dateComponents([.year, .month, .day], from: date)
                guard let year = parts.year else { continue }
                return CitationDate(year: year, month: parts.month, day: format == "MMMM yyyy" ? nil : parts.day)
            }
        }
        return nil
    }

    init(year: Int, month: Int? = nil, day: Int? = nil) {
        self.year = year
        self.month = month
        self.day = day
    }

    init(_ date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 2000, month: parts.month, day: parts.day)
    }
}

/// One author: a person (name split into given names and family name) or an organisation, as written.
enum CitationAuthor: Equatable {
    case person(given: [String], family: String)
    case organisation(String)

    private static let organisationWords: Set<String> = [
        "inc", "inc.", "ltd", "ltd.", "llc", "plc", "co.", "corp", "corp.", "company", "news", "press", "staff",
        "agency", "university", "college", "school", "institute", "organisation", "organization", "association",
        "society", "foundation", "department", "ministry", "council", "office", "committee", "group", "team",
        "editors", "editorial", "board", "network", "media", "times", "post", "journal", "magazine", "bureau",
        "centre", "center", "trust", "government", "nhs", "bbc", "cnn", "reuters", "wikipedia", "contributors",
    ]
    private static let particles: Set<String> = ["van", "von", "de", "der", "den", "da", "di", "du", "le", "la", "del", "dos", "das"]

    /// Reads one name. "By Jane Smith", "Smith, Jane", "Ludwig van Beethoven", "World Health Organization".
    static func parse(_ raw: String) -> CitationAuthor? {
        var name = raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if name.lowercased().hasPrefix("by ") { name = String(name.dropFirst(3)) }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " ,;"))
        guard !name.isEmpty, !name.lowercased().hasPrefix("http") else { return nil }
        let lowerWords = name.lowercased().split(separator: " ").map(String.init)
        if lowerWords.contains(where: { organisationWords.contains($0) }) || name.contains(where: \.isNumber) {
            return .organisation(name)
        }
        let commaParts = name.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if commaParts.count == 2 {
            let familyWords = commaParts[0].split(separator: " ").map(String.init)
            let givenWords = commaParts[1].split(separator: " ").map(String.init)
            if (1...3).contains(familyWords.count), (1...3).contains(givenWords.count) {
                return .person(given: givenWords, family: familyWords.joined(separator: " "))
            }
            return .organisation(name)
        }
        guard commaParts.count == 1 else { return .organisation(name) }
        let words = name.split(separator: " ").map(String.init)
        guard (2...4).contains(words.count) else { return .organisation(name) }
        let looksLikeName = words.allSatisfy { word in
            particles.contains(word) || (word.first?.isUppercase ?? false)
        }
        guard looksLikeName else { return .organisation(name) }
        // The family name starts at the first particle after the given name ("van Beethoven"), or is the last word.
        var familyStart = words.count - 1
        if let particle = words.indices.dropFirst().first(where: { particles.contains(words[$0]) }), particle < words.count - 1 {
            familyStart = particle
        }
        return .person(given: Array(words[..<familyStart]), family: words[familyStart...].joined(separator: " "))
    }

    /// Splits one "author" value that holds several names: "A and B", "A; B", "A, B and C".
    static func splitList(_ raw: String) -> [String] {
        var text = raw.replacingOccurrences(of: " & ", with: ";")
        text = text.replacingOccurrences(of: ", and ", with: ";")
        text = text.replacingOccurrences(of: " and ", with: ";")
        var parts = text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // "A Person, B Person": split on commas only when every piece is a whole name, never "Smith, Jane".
        parts = parts.flatMap { part -> [String] in
            let pieces = part.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if pieces.count > 1, pieces.allSatisfy({ $0.split(separator: " ").count >= 2 }) { return pieces }
            return [part]
        }
        return parts
    }

    var isOrganisation: Bool {
        if case .organisation = self { return true }
        return false
    }

    var organisationName: String? {
        if case .organisation(let name) = self { return name }
        return nil
    }

    /// "Smith, Jane Ann"
    var invertedFull: String {
        switch self {
        case .person(let given, let family): return given.isEmpty ? family : family + ", " + given.joined(separator: " ")
        case .organisation(let name): return name
        }
    }

    /// "Jane Ann Smith"
    var naturalFull: String {
        switch self {
        case .person(let given, let family): return (given + [family]).joined(separator: " ")
        case .organisation(let name): return name
        }
    }

    /// "Smith, J. A." (APA) or "Smith, J.A." (Harvard).
    func invertedInitials(spaced: Bool) -> String {
        switch self {
        case .person(let given, let family):
            let initials = given.map(Self.initial).joined(separator: spaced ? " " : "")
            return initials.isEmpty ? family : family + ", " + initials
        case .organisation(let name):
            return name
        }
    }

    /// "Jean-Paul" → "J.-P.", "Ann" → "A.", "J." → "J."
    private static func initial(_ name: String) -> String {
        name.split(separator: "-").compactMap { part in part.first.map { String($0).uppercased() + "." } }
            .joined(separator: "-")
    }
}

/// Everything a citation needs. Built from the page's metadata, or from the tab alone.
struct CitationMetadata: Equatable {
    var authors: [CitationAuthor]
    var title: String
    var siteName: String
    var url: URL
    var published: CitationDate?
    var accessed: CitationDate

    var missingAuthor: Bool { authors.isEmpty }
    var missingDate: Bool { published == nil }

    /// What the extraction script found, before any choice is made.
    struct Raw: Equatable {
        var citationAuthors: [String] = []
        var dcCreators: [String] = []
        var articleAuthors: [String] = []
        var metaAuthor = ""
        var ldAuthors: [String] = []
        var date = ""
        var siteName = ""
        var title = ""
        var canonical = ""
        var url = ""

        init() {}

        init(script values: [String: Any]) {
            func list(_ key: String) -> [String] { values[key] as? [String] ?? [] }
            func text(_ key: String) -> String { values[key] as? String ?? "" }
            citationAuthors = list("citationAuthors")
            dcCreators = list("dcCreators")
            articleAuthors = list("articleAuthors")
            metaAuthor = text("metaAuthor")
            ldAuthors = list("ldAuthors")
            date = text("date")
            siteName = text("siteName")
            title = text("title")
            canonical = text("canonical")
            url = text("url")
        }
    }

    /// Query parameters that only track where a click came from. Plain `ref` is not one of them:
    /// GitHub (and others) use `?ref=branch` to choose what the page shows.
    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "yclid", "mc_cid", "mc_eid", "igshid", "_hsenc", "_hsmi",
        "ref_src", "cmpid", "ocid", "spm",
    ]

    /// The address without tracking parameters or a fragment.
    static func cleanURL(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        components.fragment = nil
        if let items = components.queryItems {
            let kept = items.filter { item in
                let name = item.name.lowercased()
                return !name.hasPrefix("utm_") && !trackingParameters.contains(name)
            }
            components.queryItems = kept.isEmpty ? nil : kept
        }
        return components.url ?? url
    }

    /// Chooses among the sources in order: citation_author, DC.creator, article:author, author, JSON-LD.
    static func authors(from raw: Raw) -> [CitationAuthor] {
        let sources: [[String]] = [
            raw.citationAuthors,
            raw.dcCreators,
            raw.articleAuthors.filter { !$0.lowercased().hasPrefix("http") },
            raw.metaAuthor.isEmpty ? [] : CitationAuthor.splitList(raw.metaAuthor),
            raw.ldAuthors,
        ]
        guard let names = sources.first(where: { list in list.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }) else {
            return []
        }
        var seen = Set<String>()
        var result: [CitationAuthor] = []
        for name in names {
            guard let author = CitationAuthor.parse(name), seen.insert(author.naturalFull.lowercased()).inserted else { continue }
            result.append(author)
            if result.count == 25 { break }
        }
        return result
    }

    init(authors: [CitationAuthor], title: String, siteName: String, url: URL,
         published: CitationDate?, accessed: CitationDate) {
        self.authors = authors
        self.title = title
        self.siteName = siteName
        self.url = url
        self.published = published
        self.accessed = accessed
    }

    /// From the script's result, with the tab's title and address as fallbacks.
    init(raw: Raw, pageURL: URL, fallbackTitle: String, accessed: Date) {
        var url = CitationMetadata.cleanURL(pageURL)
        if let canonical = URL(string: raw.canonical), let scheme = canonical.scheme?.lowercased(),
           scheme == "https" || scheme == "http", canonical.host() != nil {
            url = CitationMetadata.cleanURL(canonical)
        }
        let host = (pageURL.host() ?? "").replacingOccurrences(of: "www.", with: "", options: .anchored)
        let clean = { (text: String) in text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
        let title = clean(raw.title)
        let site = clean(raw.siteName)
        self.init(authors: CitationMetadata.authors(from: raw),
                  title: title.isEmpty ? (clean(fallbackTitle).isEmpty ? host : clean(fallbackTitle)) : title,
                  siteName: site.isEmpty ? host : site,
                  url: url,
                  published: CitationDate.parse(raw.date),
                  accessed: CitationDate(accessed))
    }

    /// The one script that reads the page's citation metadata.
    static let extractionScript = """
    (() => {
      const metas = (selector) => Array.from(document.querySelectorAll(selector))
        .map((m) => (m.getAttribute('content') || '').trim()).filter((v) => v.length > 0);
      const first = (selectors) => {
        for (const selector of selectors) { const values = metas(selector); if (values.length) { return values[0]; } }
        return '';
      };
      const articleTypes = ['Article', 'NewsArticle', 'BlogPosting'];
      let ldAuthors = [];
      let ldDate = '';
      let found = false;
      const visit = (node) => {
        if (found || !node || typeof node !== 'object') { return; }
        if (Array.isArray(node)) { node.forEach(visit); return; }
        if (node['@graph']) { visit(node['@graph']); }
        const types = [].concat(node['@type'] || []);
        if (!found && types.some((t) => articleTypes.includes(t))) {
          found = true;
          [].concat(node.author || []).forEach((a) => {
            const name = typeof a === 'string' ? a : (a && a.name);
            if (name) { ldAuthors.push(String(name)); }
          });
          if (node.datePublished) { ldDate = String(node.datePublished); }
        }
      };
      document.querySelectorAll('script[type="application/ld+json"]').forEach((s) => {
        try { visit(JSON.parse(s.textContent)); } catch (e) {}
      });
      const canonical = document.querySelector('link[rel="canonical"]');
      return {
        citationAuthors: metas('meta[name="citation_author"]'),
        dcCreators: metas('meta[name="DC.creator"], meta[name="dc.creator"]'),
        articleAuthors: metas('meta[property="article:author"]'),
        metaAuthor: first(['meta[name="author"]']),
        ldAuthors: ldAuthors,
        date: first(['meta[name="citation_publication_date"]', 'meta[name="citation_date"]',
                     'meta[property="article:published_time"]']) || ldDate
              || first(['meta[name="date"]', 'meta[name="DC.date"]', 'meta[itemprop="datePublished"]']),
        siteName: first(['meta[property="og:site_name"]']),
        title: first(['meta[name="citation_title"]', 'meta[property="og:title"]']) || document.title || '',
        canonical: canonical ? (canonical.href || '') : '',
        url: location.href
      };
    })()
    """
}

/// A formatted citation: runs of text, some in italics.
struct Citation: Equatable {
    struct Run: Equatable {
        var text: String
        var italic: Bool
    }

    var runs: [Run] = []

    var plainText: String { runs.map(\.text).joined() }

    mutating func add(_ text: String, italic: Bool = false) {
        guard !text.isEmpty else { return }
        if let last = runs.last, last.italic == italic {
            runs[runs.count - 1].text += text
        } else {
            runs.append(Run(text: text, italic: italic))
        }
    }

    /// `<i>` for the italic runs, everything else escaped.
    var html: String {
        let body = runs.map { run -> String in
            let escaped = Citation.escape(run.text)
            return run.italic ? "<i>" + escaped + "</i>" : escaped
        }.joined()
        return "<meta charset=\"utf-8\"><span>" + body + "</span>"
    }

    static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    func attributedString(size: CGFloat = 12) -> NSAttributedString {
        let regular = NSFont(name: "Helvetica", size: size) ?? NSFont.systemFont(ofSize: size)
        let italicDescriptor = regular.fontDescriptor.withSymbolicTraits(.italic)
        let italic = NSFont(descriptor: italicDescriptor, size: size) ?? regular
        let result = NSMutableAttributedString()
        for run in runs {
            result.append(NSAttributedString(string: run.text, attributes: [.font: run.italic ? italic : regular]))
        }
        return result
    }

    var rtf: Data? {
        let attributed = attributedString()
        return attributed.rtf(from: NSRange(location: 0, length: attributed.length),
                              documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
    }

    /// One pasteboard item with plain text, RTF and HTML, so rich editors keep the italics.
    func pasteboardItem() -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(plainText, forType: .string)
        if let rtf { item.setData(rtf, forType: .rtf) }
        item.setString(html, forType: .html)
        return item
    }

    func copy(to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.writeObjects([pasteboardItem()])
    }
}

/// The three styles. English month names whatever the Mac's language, as the styles expect.
enum CitationFormatter {
    static let monthNames = ["January", "February", "March", "April", "May", "June", "July", "August",
                             "September", "October", "November", "December"]
    /// MLA 9 abbreviates months longer than four letters.
    static let mlaMonths = ["Jan.", "Feb.", "Mar.", "Apr.", "May", "June", "July", "Aug.", "Sept.", "Oct.", "Nov.", "Dec."]

    static func format(_ metadata: CitationMetadata, style: CitationStyle) -> Citation {
        switch style {
        case .mla9: return mla(metadata)
        case .apa7: return apa(metadata)
        case .harvard: return harvard(metadata)
        }
    }

    // MARK: MLA 9

    /// Author. "Title." *Site Name*, D Mon. YYYY, URL.
    static func mla(_ m: CitationMetadata) -> Citation {
        var c = Citation()
        let authors = mlaAuthors(m.authors)
        if !authors.isEmpty { c.add(withPeriod(authors) + " ") }
        c.add("“" + withPeriod(m.title) + "” ")
        var tail: [String] = []
        if let date = m.published { tail.append(mlaDate(date)) }
        tail.append(mlaURL(m.url))
        let siteDiffers = m.siteName.lowercased() != m.title.lowercased()
        if !m.siteName.isEmpty && siteDiffers {
            c.add(m.siteName, italic: true)
            c.add(", " + tail.joined(separator: ", ") + ".")
        } else {
            c.add(tail.joined(separator: ", ") + ".")
        }
        if m.published == nil { c.add(" Accessed " + mlaDate(m.accessed) + ".") }
        return c
    }

    static func mlaAuthors(_ authors: [CitationAuthor]) -> String {
        switch authors.count {
        case 0: return ""
        case 1: return authors[0].invertedFull
        case 2: return authors[0].invertedFull + ", and " + authors[1].naturalFull
        default: return authors[0].invertedFull + ", et al"
        }
    }

    static func mlaDate(_ date: CitationDate) -> String {
        var parts: [String] = []
        if let month = date.month {
            if let day = date.day { parts.append(String(day)) }
            parts.append(mlaMonths[month - 1])
        }
        parts.append(String(date.year))
        return parts.joined(separator: " ")
    }

    /// MLA leaves out "https://".
    static func mlaURL(_ url: URL) -> String {
        var text = url.absoluteString
        for scheme in ["https://", "http://"] where text.lowercased().hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
        }
        if text.hasSuffix("/") { text.removeLast() }
        return text
    }

    // MARK: APA 7

    /// Author. (YYYY, Month D). *Title*. Site Name. URL
    static func apa(_ m: CitationMetadata) -> Citation {
        var c = Citation()
        let date = "(" + apaDate(m.published) + ")."
        let authors = apaAuthors(m.authors)
        if authors.isEmpty {
            c.add(m.title, italic: true)
            c.add(endsWithTerminal(m.title) ? " " : ". ")
            c.add(date + " ")
        } else {
            c.add(withPeriod(authors) + " " + date + " ")
            c.add(m.title, italic: true)
            c.add(endsWithTerminal(m.title) ? " " : ". ")
        }
        // The site name is left out when it is the author.
        let authorIsSite = m.authors.count == 1 && m.authors[0].organisationName?.lowercased() == m.siteName.lowercased()
        if !m.siteName.isEmpty && !authorIsSite && m.siteName.lowercased() != m.title.lowercased() {
            c.add(withPeriod(m.siteName) + " ")
        }
        c.add(m.url.absoluteString)
        return c
    }

    static func apaAuthors(_ authors: [CitationAuthor]) -> String {
        let names = authors.map { $0.invertedInitials(spaced: true) }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2...20: return names.dropLast().joined(separator: ", ") + ", & " + names[names.count - 1]
        default: return names.prefix(19).joined(separator: ", ") + ", . . . " + names[names.count - 1]
        }
    }

    static func apaDate(_ date: CitationDate?) -> String {
        guard let date else { return "n.d." }
        guard let month = date.month else { return String(date.year) }
        var text = String(date.year) + ", " + monthNames[month - 1]
        if let day = date.day { text += " " + String(day) }
        return text
    }

    // MARK: Harvard (Cite Them Right)

    /// Author (YYYY) *Title*. Available at: URL (Accessed: D Month YYYY).
    static func harvard(_ m: CitationMetadata) -> Citation {
        var c = Citation()
        let year = m.published.map { String($0.year) } ?? "n.d."
        var author = harvardAuthors(m.authors)
        // No author: the site, as an organisation, takes its place.
        if author.isEmpty { author = m.siteName }
        if author.isEmpty {
            c.add(m.title, italic: true)
            c.add(" (" + year + ")" + (endsWithTerminal(m.title) ? " " : ". "))
        } else {
            c.add(author + " (" + year + ") ")
            c.add(m.title, italic: true)
            c.add(endsWithTerminal(m.title) ? " " : ". ")
        }
        c.add("Available at: " + m.url.absoluteString + " (Accessed: " + longDate(m.accessed) + ").")
        return c
    }

    static func harvardAuthors(_ authors: [CitationAuthor]) -> String {
        let names = authors.map { $0.invertedInitials(spaced: false) }
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        case 2: return names[0] + " and " + names[1]
        case 3: return names[0] + ", " + names[1] + " and " + names[2]
        default: return names[0] + " et al."
        }
    }

    /// "14 December 2026"
    static func longDate(_ date: CitationDate) -> String {
        var parts: [String] = []
        if let month = date.month {
            if let day = date.day { parts.append(String(day)) }
            parts.append(monthNames[month - 1])
        }
        parts.append(String(date.year))
        return parts.joined(separator: " ")
    }

    // MARK: Punctuation

    private static func endsWithTerminal(_ text: String) -> Bool {
        guard let last = text.last else { return false }
        return last == "." || last == "?" || last == "!"
    }

    private static func withPeriod(_ text: String) -> String {
        endsWithTerminal(text) ? text : text + "."
    }
}
