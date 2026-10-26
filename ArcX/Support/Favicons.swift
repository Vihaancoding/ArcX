import SwiftUI
import AppKit

/// Small in-memory favicon cache. Uses URLSession (no extra WKWebViews).
@MainActor
final class FaviconStore {
    static let shared = FaviconStore()

    private let cache = NSCache<NSURL, NSImage>()
    private var inFlight: [URL: Task<NSImage?, Never>] = [:]
    private var failed = Set<URL>()

    private init() {
        cache.countLimit = 400
    }

    func cached(_ url: URL) -> NSImage? {
        cache.object(forKey: url as NSURL)
    }

    func image(for url: URL) async -> NSImage? {
        if let image = cached(url) { return image }
        if failed.contains(url) { return nil }
        if let task = inFlight[url] { return await task.value }

        let task = Task<NSImage?, Never> {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            guard let (data, response) = try? await URLSession.shared.data(for: request) else { return nil }
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 { return nil }
            return NSImage(data: data)
        }
        inFlight[url] = task
        let image = await task.value
        inFlight[url] = nil
        if let image {
            cache.setObject(image, forKey: url as NSURL)
        } else {
            failed.insert(url)
        }
        return image
    }

    static func fallbackURL(for pageURL: URL?) -> URL? {
        guard let pageURL, let scheme = pageURL.scheme, scheme.hasPrefix("http"), let host = pageURL.host() else { return nil }
        return URL(string: "\(scheme)://\(host)/favicon.ico")
    }
}

/// Site icon. When no favicon can be loaded it falls back to a rounded tile with the site's
/// first letter — never a generic globe.
struct FaviconView: View {
    let faviconURL: URL?
    let pageURL: URL?
    var size: CGFloat = 16
    /// Used for the letter tile when the page has no host (e.g. a new tab).
    var fallbackText: String? = nil

    @State private var image: NSImage?
    @State private var failed = false

    private var resolvedURL: URL? { faviconURL ?? FaviconStore.fallbackURL(for: pageURL) }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
            } else if failed {
                LetterTile(letter: letter, size: size)
            } else {
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size / 4, style: .continuous))
        .task(id: resolvedURL) {
            guard let url = resolvedURL else {
                image = nil
                failed = true
                return
            }
            if let cached = FaviconStore.shared.cached(url) {
                image = cached
                failed = false
                return
            }
            var loaded = await FaviconStore.shared.image(for: url)
            if loaded == nil, let fallback = FaviconStore.fallbackURL(for: pageURL), fallback != url {
                loaded = await FaviconStore.shared.image(for: fallback)
            }
            image = loaded
            failed = loaded == nil
        }
    }

    private var letter: String {
        var host = pageURL?.host() ?? ""
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        let source = host.isEmpty ? (fallbackText ?? "") : host
        return source.first.map { String($0).uppercased() } ?? ""
    }
}

private struct LetterTile: View {
    let letter: String
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size / 4, style: .continuous)
            .fill(DS.Palette.sidebarActive)
            .overlay(
                Text(letter)
                    .font(.system(size: size * 0.62, weight: .semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
            )
    }
}
