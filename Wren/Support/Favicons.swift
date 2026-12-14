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
    /// Take the letter from `fallbackText` (a favorite's own name) rather than the host.
    var prefersFallbackText = false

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
        let named = (fallbackText ?? "").trimmingCharacters(in: .whitespaces)
        let source = (prefersFallbackText && !named.isEmpty) || host.isEmpty ? named : host
        return source.first.map { String($0).uppercased() } ?? ""
    }
}

private struct LetterTile: View {
    let letter: String
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size / 4, style: .continuous)
            .fill(DS.Palette.sidebarActive)
            .overlay {
                // A page with neither a host nor a title still gets a mark, never a blank tile.
                if letter.isEmpty {
                    Image(systemName: "globe")
                        .font(.system(size: size * 0.6, weight: .medium))
                        .foregroundStyle(DS.Palette.textSecondary)
                } else {
                    Text(letter)
                        .font(.system(size: size * 0.62, weight: .semibold))
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
    }
}

/// A tab's icon: its custom emoji or SF Symbol when set, otherwise the website's favicon.
/// Custom icons share the favicon's frame so rows keep the same optical size.
struct TabIconView: View {
    var customIcon: String?
    var customIconColor: String?
    let faviconURL: URL?
    let pageURL: URL?
    var size: CGFloat = 16
    /// Letter source for the favicon fallback tile when the page has no host.
    var fallbackText: String? = nil
    var prefersFallbackText = false

    var body: some View {
        ZStack {
            if let customIcon, !customIcon.isEmpty {
                CustomTabIcon(icon: customIcon, colorHex: customIconColor, size: size)
                    .id(customIcon + (customIconColor ?? ""))
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else {
                FaviconView(faviconURL: faviconURL, pageURL: pageURL, size: size, fallbackText: fallbackText,
                            prefersFallbackText: prefersFallbackText)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(DS.Motion.quick, value: customIcon)
        .animation(DS.Motion.quick, value: customIconColor)
    }
}

extension TabIconView {
    init(tab: BrowserTab, size: CGFloat = 16) {
        if tab.isPrivate {
            // A letter tile, never a network fetch, so nothing about the site reaches a disk cache.
            self.init(customIcon: tab.customIcon, customIconColor: tab.customIconColor,
                      faviconURL: nil, pageURL: nil, size: size,
                      fallbackText: tab.url?.host() ?? tab.displayTitle, prefersFallbackText: true)
        } else {
            self.init(customIcon: tab.customIcon, customIconColor: tab.customIconColor,
                      faviconURL: tab.faviconURL, pageURL: tab.url, size: size, fallbackText: tab.displayTitle)
        }
    }
}

/// Emoji render as text, SF Symbols as a tinted image, both fitted to `size` × `size`.
struct CustomTabIcon: View {
    let icon: String
    var colorHex: String?
    var size: CGFloat = 16

    var body: some View {
        Group {
            if SpaceIcon.isSymbol(icon) {
                Image(systemName: icon)
                    .resizable()
                    .scaledToFit()
                    .fontWeight(.medium)
                    .foregroundStyle(colorHex.flatMap { Color(hex: $0) } ?? DS.Palette.textSecondary)
                    .padding(size * 0.06)
            } else {
                Text(icon)
                    .font(.system(size: size * 0.92))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(width: size, height: size)
    }
}
