import Foundation

extension URL {
    /// The host in lower case without "www.", or nil when there is none. Shared by per-site
    /// zoom and the pinned-URL comparison so both agree on what "the same site" is.
    var siteHost: String? {
        guard var host = host()?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host
    }
}

/// Page zoom remembered per site (host without "www."), like Chrome and Arc.
/// 100% is the default and isn't stored.
enum SiteZoom {
    static let defaultsKey = "siteZoomLevels"

    static func key(for url: URL?) -> String? {
        guard let url, let scheme = url.scheme, scheme == "http" || scheme == "https" else { return nil }
        return url.siteHost
    }

    /// nil for pages without a site (about:blank, files, data URLs): their tab keeps its own zoom.
    static func level(for url: URL?) -> Double? {
        guard let key = key(for: url) else { return nil }
        return levels[key] ?? 1
    }

    static func set(_ level: Double, for url: URL?) {
        guard let key = key(for: url) else { return }
        var all = levels
        all[key] = abs(level - 1) < 0.001 ? nil : level
        UserDefaults.standard.set(all, forKey: defaultsKey)
    }

    static func resetAll() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    static var levels: [String: Double] {
        UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Double] ?? [:]
    }
}
