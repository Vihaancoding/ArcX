import SwiftUI
import AppKit
import WebKit

/// Hosts a tab's WKWebView. The web view itself is owned by the tab (so it survives
/// SwiftUI view updates and can be destroyed by the tab sleeper); this view only
/// re-parents it into the visible hierarchy.
struct WebViewRepresentable: NSViewRepresentable {
    @ObservedObject var tab: BrowserTab

    func makeNSView(context: Context) -> WebViewContainer {
        WebViewContainer()
    }

    func updateNSView(_ nsView: WebViewContainer, context: Context) {
        nsView.host(tab.webView)
    }

    static func dismantleNSView(_ nsView: WebViewContainer, coordinator: ()) {
        nsView.host(nil)
    }
}

final class WebViewContainer: NSView {
    private weak var hosted: WKWebView?

    func host(_ webView: WKWebView?) {
        if let webView, hosted === webView, webView.superview === self { return }

        if let hosted, hosted.superview === self {
            hosted.removeFromSuperview()
        }
        hosted = nil

        guard let webView else { return }
        webView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: trailingAnchor),
            webView.topAnchor.constraint(equalTo: topAnchor),
            webView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
        hosted = webView
        PerfProbe.sinceSwitch("switchToPageAttached")
        Task { @MainActor [weak webView] in
            guard let webView, let window = webView.window else { return }
            if !(window.firstResponder is NSTextView) {
                window.makeFirstResponder(webView)
            }
        }
    }
}

/// What the page's context menu needs from the browser for its Developer submenu.
struct DeveloperMenu {
    let isEnabled: () -> Bool
    let perform: (DevAction) -> Void
}

/// The browser's WKWebView. Adds "Open Link in Peek" to the link context menu, and since
/// ArcX opens new windows as tabs, labels WebKit's "Open Link in New Window" accordingly.
final class BrowserWebView: WKWebView {
    /// Set while WebKit opens the link chosen with "Open Link in Peek".
    private var peekRequestedAt: Date?
    /// Set while WebKit opens the link chosen with "Open Link in Private Tab".
    private var privateRequestedAt: Date?

    /// Set by the browser; adds the Developer submenu to the page's context menu in Developer Mode.
    var developerActions: DeveloperMenu?

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        addDeveloperItems(to: menu)
        guard let index = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLinkInNewWindow" }) else {
            return
        }
        let newWindow = menu.items[index]
        newWindow.title = "Open Link in New Tab"
        let peek = NSMenuItem(title: "Open Link in Peek", action: #selector(openLinkInPeek(_:)), keyEquivalent: "")
        peek.target = self
        peek.representedObject = newWindow
        menu.insertItem(peek, at: index + 1)
        let privateItem = NSMenuItem(title: "Open Link in Private Tab", action: #selector(openLinkInPrivateTab(_:)), keyEquivalent: "")
        privateItem.target = self
        privateItem.representedObject = newWindow
        menu.insertItem(privateItem, at: index + 2)
    }

    private func addDeveloperItems(to menu: NSMenu) {
        guard let developerActions, developerActions.isEnabled() else { return }
        let hasPage = url.flatMap { PageIdentity.key($0) } != nil
        let submenu = NSMenu(title: "Developer")
        for action in DevAction.allCases {
            // Hide what cannot apply: page actions need a web page, site data needs a host.
            switch action {
            case .diagnostics: break
            case .clearSiteData where !hasPage: continue
            case _ where !hasPage: continue
            default: break
            }
            let item = NSMenuItem(title: action.title, action: #selector(runDeveloperAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = action.rawValue
            item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
            submenu.addItem(item)
            if [.inspect, .hardReload, .copyTitleAndURL, .openInSplit].contains(action) { submenu.addItem(.separator()) }
        }
        guard submenu.numberOfItems > 0 else { return }
        let root = NSMenuItem(title: "Developer", action: nil, keyEquivalent: "")
        root.submenu = submenu
        root.image = NSImage(systemSymbolName: "hammer", accessibilityDescription: nil)
        menu.addItem(.separator())
        menu.addItem(root)
    }

    @objc private func runDeveloperAction(_ sender: NSMenuItem) {
        guard let action = DevAction(rawValue: sender.tag) else { return }
        developerActions?.perform(action)
    }

    /// Runs WebKit's own "open in new window" action (which knows the clicked link) and marks
    /// the window it creates for the Peek.
    @objc private func openLinkInPeek(_ sender: NSMenuItem) {
        guard let original = sender.representedObject as? NSMenuItem, let action = original.action else { return }
        peekRequestedAt = Date()
        NSApp.sendAction(action, to: original.target, from: original)
    }

    /// Same trick as Peek: WebKit's own action knows the clicked link. The browser then opens
    /// the link's URL in a new private tab instead of adopting WebKit's window.
    @objc private func openLinkInPrivateTab(_ sender: NSMenuItem) {
        guard let original = sender.representedObject as? NSMenuItem, let action = original.action else { return }
        privateRequestedAt = Date()
        NSApp.sendAction(action, to: original.target, from: original)
    }

    /// True once, right after "Open Link in Private Tab".
    func takePrivateRequest() -> Bool {
        defer { privateRequestedAt = nil }
        guard let privateRequestedAt else { return false }
        return Date().timeIntervalSince(privateRequestedAt) < 5
    }

    /// True once, right after "Open Link in Peek".
    func takePeekRequest() -> Bool {
        defer { peekRequestedAt = nil }
        guard let peekRequestedAt else { return false }
        return Date().timeIntervalSince(peekRequestedAt) < 5
    }
}

/// WKNavigationDelegate + WKUIDelegate for one tab. Download delegation is handed to
/// `DownloadManager` (WKDownloadDelegate) as soon as a navigation becomes a download.
@MainActor
final class WebViewController: NSObject, WKNavigationDelegate, WKUIDelegate {
    weak var tab: BrowserTab?
    weak var state: BrowserState?
    private var observations: [NSKeyValueObservation] = []

    private static let allowedSchemes: Set<String> = ["http", "https", "about", "data", "blob", "file", "javascript"]

    private static let faviconScript = """
    (() => {
      const link = document.querySelector("link[rel~='icon'][sizes='32x32'], link[rel~='icon'], link[rel='shortcut icon'], link[rel='apple-touch-icon']");
      return link ? link.href : "";
    })()
    """

    init(tab: BrowserTab, state: BrowserState) {
        self.tab = tab
        self.state = state
    }

    func attach(_ webView: WKWebView) {
        if let tab { state?.diagnostics.lifecycle(tab, "Web view created") }
        webView.navigationDelegate = self
        webView.uiDelegate = self
        observations = [
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.sync(view) }
            },
            webView.observe(\.url, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.sync(view) }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.sync(view) }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.sync(view) }
            },
            webView.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.sync(view) }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
                MainActor.assumeIsolated { self?.sync(view) }
            }
        ]
    }

    func detach(_ webView: WKWebView) {
        if let tab { state?.diagnostics.lifecycle(tab, "Web view released (tab slept or closed)") }
        state?.permissions.cancelPending(for: webView)
        observations.forEach { $0.invalidate() }
        observations = []
        if webView.navigationDelegate === self { webView.navigationDelegate = nil }
        if webView.uiDelegate === self { webView.uiDelegate = nil }
    }

    private func sync(_ webView: WKWebView) {
        guard let tab, tab.webView === webView else { return }
        var changed = false
        if let url = webView.url, tab.url != url { tab.url = url; changed = true }
        if let title = webView.title, !title.isEmpty, tab.title != title { tab.title = title; changed = true }
        var loadChanged = false
        if tab.isLoading != webView.isLoading { tab.isLoading = webView.isLoading; changed = true; loadChanged = true }
        if abs(tab.progress - webView.estimatedProgress) > 0.001 { tab.progress = webView.estimatedProgress; loadChanged = true }
        if loadChanged { tab.refreshLoadIndicator() }
        if tab.canGoBack != webView.canGoBack { tab.canGoBack = webView.canGoBack }
        if tab.canGoForward != webView.canGoForward { tab.canGoForward = webView.canGoForward }
        if changed {
            state?.extensions.tabChanged(tab)
            state?.screenTimeTracker.refresh()
        }
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        if navigationAction.shouldPerformDownload { return .download }
        guard let url = navigationAction.request.url else { return .allow }
        let scheme = url.scheme?.lowercased() ?? ""

        if !Self.allowedSchemes.contains(scheme) {
            // mailto:, tel:, facetime:, app links…
            NSWorkspace.shared.open(url)
            return .cancel
        }

        if navigationAction.navigationType == .linkActivated, let tab, let state {
            let flags = navigationAction.modifierFlags
            if flags.contains(.command) {
                state.openInNewTab(url, from: tab, select: flags.contains(.shift))
                return .cancel
            }
            // ⇧-click peeks at a link; pinned tabs peek at links to other sites.
            if tab !== state.peekTab, scheme == "http" || scheme == "https",
               flags.contains(.shift) || (navigationAction.targetFrame?.isMainFrame == true && state.shouldPeek(url, from: tab)) {
                state.openPeek(url, from: tab)
                return .cancel
            }
        }
        return .allow
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if !navigationResponse.canShowMIMEType { return .download }
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().hasPrefix("attachment") {
            return .download
        }
        return .allow
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        state?.downloads.begin(download, tab: tab)
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        state?.downloads.begin(download, tab: tab)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if let tab, tab.webView === webView { state?.diagnostics.started(tab, url: webView.url) }
    }

    func webView(_ webView: WKWebView, didReceiveServerRedirectForProvisionalNavigation navigation: WKNavigation!) {
        if let tab, tab.webView === webView { state?.diagnostics.redirected(tab, to: webView.url) }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        if let tab, tab.webView === webView { state?.diagnostics.committed(tab, url: webView.url) }
        // The page that asked is gone (navigation or redirect landed): drop its open prompts.
        state?.permissions.cancelPending(for: webView)
        sync(webView)
        guard let tab, tab.webView === webView else { return }
        if tab.adoptsRedirectedPinnedURL {
            tab.adoptsRedirectedPinnedURL = false
            if tab.isPinned, let url = webView.url { tab.pinnedURL = url }
        }
        state?.applySiteZoom(to: tab, webView: webView)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if let tab, tab.webView === webView { state?.diagnostics.finished(tab, url: webView.url) }
        sync(webView)
        guard let tab, let state, tab.webView === webView else { return }
        tab.showSnapshotOverlay = false

        if let url = webView.url, let scheme = url.scheme, scheme == "http" || scheme == "https" {
            state.recordHistory(url: url, title: webView.title ?? "", in: tab)
        }

        if let y = tab.pendingScrollRestore {
            tab.pendingScrollRestore = nil
            webView.evaluateJavaScript("window.scrollTo(0, \(Int(y)));", in: nil, in: .defaultClient, completionHandler: nil)
        }

        let pageURL = webView.url
        webView.evaluateJavaScript(Self.faviconScript, in: nil, in: .defaultClient) { [weak self] result in
            let href = (try? result.get()) as? String
            Task { @MainActor in self?.applyFavicon(href: href, pageURL: pageURL) }
        }
        state.scheduleSave()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handle(error, in: webView, provisional: true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handle(error, in: webView, provisional: false)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let tab { state?.diagnostics.processTerminated(tab) }
        // The WebContent process crashed or was killed under memory pressure: reload.
        webView.reload()
    }

    private func handle(_ error: Error, in webView: WKWebView, provisional: Bool) {
        if let tab, (error as NSError).code != NSURLErrorCancelled { state?.diagnostics.failed(tab, error: error, provisional: provisional) }
        sync(webView)
        tab?.showSnapshotOverlay = false
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled { return }
        // 102: frame load interrupted (e.g. turned into a download). 204: handled by a plug-in.
        if nsError.domain == "WebKitErrorDomain" && (nsError.code == 102 || nsError.code == 204) { return }
        guard provisional else { return }
        let failingURL = (nsError.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url ?? tab?.url
        webView.loadHTMLString(ErrorPage.html(for: nsError, url: failingURL), baseURL: failingURL)
    }

    private func applyFavicon(href: String?, pageURL: URL?) {
        // Private tabs never fetch favicons: the fetch would go through the shared URL cache on disk.
        guard let tab, !tab.isPrivate else { return }
        let icon: URL?
        if let href, !href.isEmpty, let url = URL(string: href) {
            icon = url
        } else {
            icon = FaviconStore.fallbackURL(for: pageURL)
        }
        if tab.faviconURL != icon {
            tab.faviconURL = icon
        }
    }

    // MARK: WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let state, let tab else { return nil }
        // window.open / target=_blank: WebKit requires us to use the supplied configuration.
        let url = navigationAction.request.url
        if (webView as? BrowserWebView)?.takePrivateRequest() == true {
            // The supplied configuration holds the opener's store, so don't use it: load the URL
            // in a fresh private tab and decline WebKit's window.
            if let url { state.newPrivateTab(url: url, in: state.owner(of: tab)) }
            return nil
        }
        let newWebView = state.makeWebView(configuration: configuration)
        // Sized popups (usually "Sign in with…" windows) and pinned tabs' links to other sites
        // open in a Peek, which keeps window.opener working.
        let peekRequested = (webView as? BrowserWebView)?.takePeekRequest() == true
        let sizedPopup = windowFeatures.width != nil && windowFeatures.height != nil
        let wantsPeek = peekRequested || sizedPopup
            || (navigationAction.navigationType == .linkActivated && state.shouldPeek(url, from: tab))
        if !(wantsPeek && state.adoptPeek(newWebView, opener: tab, url: url)) {
            state.adoptPopup(newWebView, opener: tab, url: url)
        }
        return newWebView
    }

    func webViewDidClose(_ webView: WKWebView) {
        guard let tab, let state, tab.webView === webView else { return }
        if tab === state.peekTab {
            state.closePeek()
            return
        }
        // A page closing itself shouldn't remove a pinned tab.
        if tab.isPinned { state.unloadTab(tab) } else { state.closeTab(tab) }
    }

    /// Camera and microphone. The page's `getUserMedia` call lands here with the requesting
    /// origin; the answer is a saved choice or the user's reply to ArcX's prompt, and then macOS's
    /// own camera/microphone authorization. `.prompt` is never returned, so WebKit shows no second
    /// prompt, and nothing is granted without one of those answers.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor @Sendable (WKPermissionDecision) -> Void) {
        permissionLog.notice("media capture requested by \(origin.protocol, privacy: .public)://\(origin.host, privacy: .public)")
        let kinds: [SitePermission]
        switch type {
        case .camera: kinds = [.camera]
        case .microphone: kinds = [.microphone]
        case .cameraAndMicrophone: kinds = [.camera, .microphone]
        @unknown default: decisionHandler(.deny); return
        }
        guard let state, origin.protocol == "https" || origin.host == "localhost" || origin.host == "127.0.0.1" else {
            permissionLog.error("media capture denied: insecure origin or no state")
            decisionHandler(.deny)
            return
        }
        let key = SiteOrigin.key(scheme: origin.protocol, host: origin.host, port: origin.port)
        Task { @MainActor in
            let outcome = await state.permissions.request(kinds, webView: webView, origin: key, host: origin.host)
            permissionLog.notice("media capture outcome: \(String(describing: outcome), privacy: .public)")
            decisionHandler(outcome == .granted ? .grant : .deny)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        let alert = NSAlert()
        alert.messageText = Self.originTitle(frame)
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        _ = await present(alert, for: webView)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        let alert = NSAlert()
        alert.messageText = Self.originTitle(frame)
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        return await present(alert, for: webView) == .alertFirstButtonReturn
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo) async -> String? {
        let alert = NSAlert()
        alert.messageText = Self.originTitle(frame)
        alert.informativeText = prompt
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.stringValue = defaultText ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        let response = await present(alert, for: webView)
        return response == .alertFirstButtonReturn ? field.stringValue : nil
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
                 initiatedByFrame frame: WKFrameInfo) async -> [URL]? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        let response: NSApplication.ModalResponse
        if let window = webView.window {
            response = await withCheckedContinuation { continuation in
                panel.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
        } else {
            response = panel.runModal()
        }
        return response == .OK ? panel.urls : nil
    }

    private func present(_ alert: NSAlert, for webView: WKWebView) async -> NSApplication.ModalResponse {
        if let window = webView.window {
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
        }
        return alert.runModal()
    }

    private static func originTitle(_ frame: WKFrameInfo) -> String {
        let host = frame.securityOrigin.host
        return host.isEmpty ? "This page says" : "\(host) says"
    }
}

enum ErrorPage {
    static func html(for error: NSError, url: URL?) -> String {
        let link = escape(url?.absoluteString ?? "")
        let message = escape(error.localizedDescription)
        return """
        <!doctype html>
        <html><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <title>Can’t open page</title>
        <style>
        :root { --secondary: #5f5f66; --accent: #5b3fd6; }
        @media (prefers-color-scheme: dark) { :root { --secondary: #a3a3ab; --accent: #a99bff; } }
        body { font: 15px -apple-system, sans-serif; display: flex; align-items: center; justify-content: center; height: 85vh; color: var(--secondary); }
        main { max-width: 480px; text-align: center; line-height: 1.45; }
        h1 { font-size: 22px; color: CanvasText; font-weight: 600; margin-bottom: 8px; }
        a { color: var(--accent); font-weight: 500; }
        code { font-size: 12px; word-break: break-all; }
        </style></head>
        <body><main>
        <h1>ArcX can’t open this page</h1>
        <p>\(message)</p>
        <p><code>\(link)</code></p>
        <p><a href="\(link)">Try again</a></p>
        </main></body></html>
        """
    }

    private static func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
