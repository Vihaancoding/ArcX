import Foundation

/// Decides whether a page is "the same place" as a favorite. The sidebar uses it to outline the
/// favorite the current tab is showing, and favorites use it to avoid duplicates.
///
/// Equivalent spellings of one address compare equal: scheme (http/https), a leading `www.`,
/// letter case in the host, default ports, a trailing slash, a fragment and the order of query
/// parameters. A favorite without a query also matches the same page with one (tracking
/// parameters, `?hl=en`); a favorite with a query needs the same query.
enum FavoriteMatch {
    static func matches(_ favorite: URL, _ page: URL?) -> Bool {
        guard let page else { return false }
        guard let a = Key(favorite), let b = Key(page) else {
            // Addresses without a host (data: pages and the like) compare as written.
            return strippingFragment(favorite) == strippingFragment(page)
        }
        guard a.host == b.host, a.port == b.port, a.path == b.path else { return false }
        return a.query.isEmpty || a.query == b.query
    }

    private struct Key {
        let host: String
        let port: Int?
        let path: String
        let query: [String]

        init?(_ url: URL) {
            guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  var host = components.host?.lowercased(), !host.isEmpty else { return nil }
            if host.hasPrefix("www.") { host.removeFirst(4) }
            if host.hasSuffix(".") { host.removeLast() }
            self.host = host
            let isDefaultPort = components.port == nil
                || (components.scheme == "https" && components.port == 443)
                || (components.scheme == "http" && components.port == 80)
            port = isDefaultPort ? nil : components.port
            var path = components.percentEncodedPath
            while path.hasSuffix("/") { path.removeLast() }
            self.path = path
            query = (components.percentEncodedQueryItems ?? [])
                .map { "\($0.name)=\($0.value ?? "")" }
                .sorted()
        }
    }

    private static func strippingFragment(_ url: URL) -> String {
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = nil
        return components?.string ?? url.absoluteString
    }
}
