import Foundation
import AppKit
import WebKit

/// What the developer panel shows.
enum DevPanelTab: String, CaseIterable, Identifiable {
    case diagnostics = "Navigation"
    case console = "Console"
    case source = "Source"
    case viewport = "Viewport"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .diagnostics: return "arrow.triangle.turn.up.right.diamond"
        case .console: return "terminal"
        case .source: return "chevron.left.forwardslash.chevron.right"
        case .viewport: return "rectangle.dashed"
        }
    }
}

/// Actions of the developer menus (page context menu, site controls, command bar).
enum DevAction: Int, CaseIterable {
    case inspect, reload, hardReload, viewSource, copyURL, copyTitleAndURL, openInNewTab, openInSplit, clearSiteData, diagnostics

    var title: String {
        switch self {
        case .inspect: return "Open Web Inspector"
        case .reload: return "Reload"
        case .hardReload: return "Hard Reload (Bypass Cache)"
        case .viewSource: return "View Page Source"
        case .copyURL: return "Copy Page URL"
        case .copyTitleAndURL: return "Copy Page Title and URL"
        case .openInNewTab: return "Open Page in New Tab"
        case .openInSplit: return "Open Page in Split View"
        case .clearSiteData: return "Clear Data for This Site…"
        case .diagnostics: return "Navigation Diagnostics"
        }
    }

    var symbol: String {
        switch self {
        case .inspect: return "scope"
        case .reload: return "arrow.clockwise"
        case .hardReload: return "arrow.clockwise.circle"
        case .viewSource: return "chevron.left.forwardslash.chevron.right"
        case .copyURL: return "link"
        case .copyTitleAndURL: return "doc.on.doc"
        case .openInNewTab: return "plus.square.on.square"
        case .openInSplit: return "rectangle.split.2x1"
        case .clearSiteData: return "trash"
        case .diagnostics: return "waveform.path.ecg"
        }
    }
}

// MARK: - Viewport

struct ViewportSize: Equatable {
    var width: Int
    var height: Int
    var name: String

    static let presets: [ViewportSize] = [
        ViewportSize(width: 375, height: 667, name: "Small phone"),
        ViewportSize(width: 393, height: 852, name: "Phone"),
        ViewportSize(width: 430, height: 932, name: "Large phone"),
        ViewportSize(width: 744, height: 1133, name: "Tablet"),
        ViewportSize(width: 1024, height: 768, name: "Tablet landscape"),
        ViewportSize(width: 1280, height: 800, name: "Laptop"),
        ViewportSize(width: 1920, height: 1080, name: "Desktop")
    ]

    static let limits = 200...4000

    var label: String { "\(width) × \(height)" }
}

// MARK: - Navigation diagnostics

struct DiagnosticEvent: Identifiable, Equatable {
    enum Kind: String {
        case started = "START"
        case redirect = "REDIRECT"
        case committed = "COMMIT"
        case finished = "FINISH"
        case failed = "FAIL"
        case terminated = "CRASH"
        case lifecycle = "VIEW"
    }

    let id = UUID()
    let time: Date
    let tabID: UUID?
    let tabTitle: String
    let kind: Kind
    let detail: String
}

/// A short in-memory log of what WebKit's navigation callbacks report. It is a navigation log,
/// not a network inspector: WebKit doesn't hand an app the individual requests of a page. Nothing is
/// written to disk and it holds the most recent events only.
@MainActor
final class NavigationDiagnostics: ObservableObject {
    nonisolated static let capacity = 300

    @Published private(set) var events: [DiagnosticEvent] = []
    var isRecording = true

    private var startedAt: [UUID: Date] = [:]
    private var committedAt: [UUID: Date] = [:]

    func started(_ tab: BrowserTab, url: URL?, now: Date = Date()) {
        startedAt[tab.id] = now
        committedAt[tab.id] = nil
        add(.started, tab, url?.absoluteString ?? "(no address)", now)
    }

    func redirected(_ tab: BrowserTab, to url: URL?, now: Date = Date()) {
        add(.redirect, tab, "→ " + (url?.absoluteString ?? "(unknown)"), now)
    }

    func committed(_ tab: BrowserTab, url: URL?, now: Date = Date()) {
        committedAt[tab.id] = now
        add(.committed, tab, (url?.absoluteString ?? "") + Self.elapsed(since: startedAt[tab.id], now: now, prefix: "  ·  first response after "), now)
    }

    func finished(_ tab: BrowserTab, url: URL?, now: Date = Date()) {
        add(.finished, tab, (url?.absoluteString ?? "") + Self.elapsed(since: startedAt[tab.id], now: now, prefix: "  ·  loaded in "), now)
        startedAt[tab.id] = nil
    }

    func failed(_ tab: BrowserTab, error: Error, provisional: Bool, now: Date = Date()) {
        let ns = error as NSError
        add(.failed, tab, "\(ns.localizedDescription) (\(ns.domain) \(ns.code))\(provisional ? "" : " after the page began loading")", now)
        startedAt[tab.id] = nil
    }

    func processTerminated(_ tab: BrowserTab, now: Date = Date()) {
        add(.terminated, tab, "The page's web content process ended; ArcX reloads the page.", now)
    }

    func lifecycle(_ tab: BrowserTab, _ text: String, now: Date = Date()) {
        add(.lifecycle, tab, text, now)
    }

    func clear() { events = [] }

    private func add(_ kind: DiagnosticEvent.Kind, _ tab: BrowserTab, _ detail: String, _ now: Date) {
        guard isRecording else { return }
        events.append(DiagnosticEvent(time: now, tabID: tab.id, tabTitle: tab.displayTitle, kind: kind, detail: detail))
        if events.count > Self.capacity { events.removeFirst(events.count - Self.capacity) }
    }

    nonisolated static func elapsed(since start: Date?, now: Date, prefix: String) -> String {
        guard let start else { return "" }
        let ms = max(0, now.timeIntervalSince(start) * 1000)
        return prefix + (ms >= 1000 ? String(format: "%.2f s", ms / 1000) : String(format: "%.0f ms", ms))
    }
}

// MARK: - Web Inspector

enum WebInspector {
    /// Opens WebKit's own Web Inspector for `webView`. The public switch is `isInspectable`, which
    /// puts "Inspect Element" in the page's context menu and lets Safari attach; WebKit has no public
    /// call that opens the inspector window, so this uses the selector WebKit itself uses, only after
    /// checking that it exists on this system. Returns false when it doesn't, and the caller says so.
    @MainActor
    static func show(_ webView: WKWebView, console: Bool = false) -> Bool {
        guard webView.isInspectable else { return false }
        let accessor = NSSelectorFromString("_inspector")
        guard webView.responds(to: accessor),
              let inspector = webView.perform(accessor)?.takeUnretainedValue() as? NSObject else { return false }
        let selector = NSSelectorFromString(console ? "showConsole" : "show")
        if inspector.responds(to: selector) {
            inspector.perform(selector)
            return true
        }
        let fallback = NSSelectorFromString("show")
        guard inspector.responds(to: fallback) else { return false }
        inspector.perform(fallback)
        return true
    }
}

// MARK: - Page source

enum PageSource {
    /// The page's main resource as it was loaded, taken from WebKit's web archive. (Fetching the
    /// address again would show what a signed-out visitor gets, and the DOM would show the page after
    /// scripts ran, so neither is the source.)
    nonisolated static func mainResource(fromArchive data: Data) -> String? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
              let main = plist["WebMainResource"] as? [String: Any],
              let bytes = main["WebResourceData"] as? Data else { return nil }
        return String(decoding: bytes, as: UTF8.self)
    }
}
