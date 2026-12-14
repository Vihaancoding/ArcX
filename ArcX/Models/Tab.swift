import AppKit
import WebKit

/// A browser tab. The `WKWebView` is optional: a sleeping tab keeps only its
/// URL, title, favicon, scroll position, WebKit session state and a small snapshot.
@MainActor
final class BrowserTab: ObservableObject, Identifiable {
    let id: UUID
    /// A private tab: it uses BrowserState's shared, non-persistent data store and is never saved,
    /// recorded in history or the Archive, slept, archived or shown to extensions.
    let isPrivate: Bool

    @Published var url: URL?
    @Published var title: String
    @Published var faviconURL: URL?
    @Published var isPinned: Bool {
        didSet { if !isPinned { pinnedURL = nil } }
    }
    /// Arc's "pinned URL": the page a pinned tab goes back to when it is reset or unloaded.
    @Published var pinnedURL: URL?
    @Published var folder: String?
    /// Emoji or SF Symbol name shown instead of the favicon (nil = website icon).
    @Published var customIcon: String?
    /// "#RRGGBB" tint used when `customIcon` is an SF Symbol.
    @Published var customIconColor: String?
    /// Name the user gave the tab. The page title keeps updating underneath it.
    @Published var customTitle: String?

    @Published var isLoading = false
    @Published var progress: Double = 0
    /// How the chrome presents the load (debounced, forward-only, fades when done). `isLoading`
    /// stays the raw truth, e.g. for the Reload / Stop button.
    @Published private(set) var loadIndicator = LoadIndicator()
    private var loadPresentation = LoadPresentation()
    private var loadIndicatorTask: Task<Void, Never>?
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var zoom: Double = 1

    /// Compressed (JPEG-backed) snapshot shown while the tab sleeps or wakes up.
    @Published var snapshot: NSImage?
    @Published var showSnapshotOverlay = false
    /// "Save password?" offer after a sign-in on this tab.
    @Published var passwordPrompt: PasswordPrompt?

    @Published private(set) var webView: WKWebView?

    var scrollY: Double = 0
    var pendingScrollRestore: Double?
    var savedInteractionState: Data?
    var snapshotBytes = 0
    var lastActive = Date()
    var sleptAt: Date?
    var activeDownloads = 0
    /// Set while a pinned tab loads its pinned URL: where the server redirects it (/ → /app/home)
    /// becomes the pinned URL, so the redirect doesn't count as navigating away.
    var adoptsRedirectedPinnedURL = false
    /// ArcX moved this tab's video into Picture in Picture when you switched away; switching
    /// back brings it home.
    var autoPictureInPicture = false

    private var controller: WebViewController?

    init(id: UUID = UUID(), url: URL?, title: String, faviconURL: URL? = nil, isPinned: Bool = false, folder: String? = nil,
         isPrivate: Bool = false) {
        self.id = id
        self.isPrivate = isPrivate
        self.url = url
        self.title = title
        self.faviconURL = faviconURL
        self.isPinned = isPinned
        self.folder = folder
        self.pinnedURL = isPinned ? url : nil
        self.sleptAt = Date()
    }

    convenience init(record: TabRecord, pinned: Bool) {
        self.init(id: record.id, url: record.url, title: record.title, faviconURL: record.faviconURL, isPinned: pinned, folder: record.folder)
        scrollY = record.scrollY ?? 0
        zoom = record.zoom ?? 1
        savedInteractionState = record.interactionState
        lastActive = record.lastActive ?? Date()
        customIcon = record.customIcon
        customIconColor = record.customIconColor
        customTitle = record.customTitle
        // Sessions saved before pinned URLs existed fall back to the page the tab was on.
        if pinned { pinnedURL = record.pinnedURL ?? record.url }
    }

    var record: TabRecord {
        TabRecord(
            id: id,
            url: webView?.url ?? url,
            title: title,
            faviconURL: faviconURL,
            folder: folder,
            scrollY: scrollY > 0 ? scrollY : nil,
            zoom: zoom == 1 ? nil : zoom,
            interactionState: (webView?.interactionState as? Data) ?? savedInteractionState,
            lastActive: lastActive,
            customIcon: customIcon,
            customIconColor: customIconColor,
            pinnedURL: isPinned ? pinnedURL : nil,
            customTitle: customTitle
        )
    }

    var isAsleep: Bool { webView == nil }

    /// A pinned tab that has navigated away from its pinned URL (Arc shows a "/" and a reset button).
    var hasLeftPinnedURL: Bool {
        guard isPinned, let pinnedURL, let url else { return false }
        return !Self.samePage(url, pinnedURL)
    }

    /// Compares pages, ignoring the fragment, a trailing slash, letter case in the host and "www.".
    nonisolated static func samePage(_ a: URL, _ b: URL) -> Bool {
        func key(_ url: URL) -> String {
            let host = url.siteHost ?? ""
            // http → https upgrades are the same page.
            var scheme = (url.scheme ?? "").lowercased()
            if scheme == "https" { scheme = "http" }
            var path = url.path()
            while path.hasSuffix("/") { path.removeLast() }
            let query = url.query().map { "?" + $0 } ?? ""
            return "\(scheme)://\(host)\(path)\(query)"
        }
        return key(a) == key(b)
    }

    var displayTitle: String {
        if let customTitle, !customTitle.isEmpty { return customTitle }
        return pageTitle
    }

    /// The page's own title, ignoring any name the user gave the tab.
    var pageTitle: String {
        if !title.isEmpty { return title }
        return url?.host() ?? "New Tab"
    }

    /// Call whenever `isLoading` or `progress` may have changed.
    func refreshLoadIndicator() {
        let next = loadPresentation.update(isLoading: isLoading, estimated: progress, now: Date())
        if loadIndicator != loadPresentation.indicator { loadIndicator = loadPresentation.indicator }
        loadIndicatorTask?.cancel()
        loadIndicatorTask = nil
        guard let next else { return }
        loadIndicatorTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0.01, next.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.refreshLoadIndicator()
        }
    }

    func attach(webView: WKWebView, controller: WebViewController) {
        detachWebView()
        self.webView = webView
        self.controller = controller
        controller.attach(webView)
        sleptAt = nil
    }

    /// Destroys the web view. Its WebContent process memory is released by WebKit.
    func detachWebView() {
        guard let webView else { return }
        controller?.detach(webView)
        webView.stopLoading()
        webView.removeFromSuperview()
        self.webView = nil
        controller = nil
        isLoading = false
        progress = 0
        loadPresentation = LoadPresentation()
        loadIndicator = LoadIndicator()
        loadIndicatorTask?.cancel()
        loadIndicatorTask = nil
        sleptAt = Date()
    }

    /// Bumped by each snapshot capture and each clear, so an encode that finishes late
    /// never replaces a newer snapshot (or brings back a cleared one).
    var snapshotRequest = 0

    func setSnapshot(_ image: NSImage?, bytes: Int) {
        if image == nil { snapshotRequest += 1 }
        snapshot = image
        snapshotBytes = image == nil ? 0 : bytes
    }
}
