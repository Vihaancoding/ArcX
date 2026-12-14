import AppKit
import AVFoundation
import CoreLocation
import UserNotifications
import WebKit
import os

let permissionLog = Logger(subsystem: "local.arcx.browser", category: "permissions")

// MARK: - macOS (system) authorization

/// What macOS itself says about ArcX — read here, never overridden. A site-level "Allow" cannot
/// grant anything the user turned off in System Settings › Privacy & Security.
enum SystemAccess: Equatable {
    case authorized, notDetermined, denied, restricted

    /// Last known notification state; notifications are only queryable asynchronously.
    @MainActor static var cachedNotifications: SystemAccess = .notDetermined

    @MainActor
    static func status(_ permission: SitePermission) -> SystemAccess {
        switch permission {
        case .camera: return map(AVCaptureDevice.authorizationStatus(for: .video))
        case .microphone: return map(AVCaptureDevice.authorizationStatus(for: .audio))
        case .location:
            switch CLLocationManager().authorizationStatus {
            case .notDetermined: return .notDetermined
            case .restricted: return .restricted
            case .denied: return .denied
            default: return .authorized
            }
        case .notifications: return cachedNotifications
        // The system screen picker and a user-initiated paste carry their own consent.
        case .screenSharing, .clipboard: return .authorized
        }
    }

    @MainActor
    static func refreshNotifications() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: cachedNotifications = .notDetermined
        case .denied: cachedNotifications = .denied
        default: cachedNotifications = .authorized
        }
    }

    /// Asks macOS (once; afterwards macOS answers without prompting). Only camera, microphone and
    /// notifications can be asked for here; location is requested by WebKit itself.
    @MainActor
    static func request(_ permission: SitePermission) async -> SystemAccess {
        switch permission {
        case .camera:
            _ = await AVCaptureDevice.requestAccess(for: .video)
        case .microphone:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .notifications:
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            await refreshNotifications()
        case .location, .screenSharing, .clipboard:
            break
        }
        return status(permission)
    }

    @MainActor
    static func openSettings(for permission: SitePermission) {
        let pane: String
        switch permission {
        case .camera: pane = "com.apple.preference.security?Privacy_Camera"
        case .microphone: pane = "com.apple.preference.security?Privacy_Microphone"
        case .location: pane = "com.apple.preference.security?Privacy_LocationServices"
        case .notifications: pane = "com.apple.Notifications-Settings.extension"
        case .screenSharing: pane = "com.apple.preference.security?Privacy_ScreenCapture"
        case .clipboard: pane = "com.apple.preference.security"
        }
        if let url = URL(string: "x-apple.systempreferences:" + pane) { NSWorkspace.shared.open(url) }
    }

    private static func map(_ status: AVAuthorizationStatus) -> SystemAccess {
        switch status {
        case .authorized: return .authorized
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        default: return .denied
        }
    }
}

// MARK: - Prompting

enum PermissionOutcome: Equatable {
    case granted
    /// The user (or a saved "Block") said no.
    case denied
    /// No answer: the page navigated, the tab closed, or there was no window to ask in.
    case dismissed
    /// The site is allowed but macOS has the permission off.
    case systemBlocked
}

/// Asks the user, applies saved decisions and then checks macOS. Every request goes through
/// `request(_:…)`, which is the only path to a grant, and a grant is never given silently: it needs
/// a saved "Allow" for this profile + origin or an explicit answer to the prompt.
@MainActor
final class PermissionCoordinator {
    unowned let state: BrowserState
    private var busy: Set<ObjectIdentifier> = []
    private var generation: [ObjectIdentifier: Int] = [:]
    private var activeAlerts: [ObjectIdentifier: NSAlert] = [:]

    init(state: BrowserState) {
        self.state = state
    }

    func tab(owning webView: WKWebView) -> BrowserTab? {
        if let peek = state.peekTab, peek.webView === webView { return peek }
        return state.spaces.lazy.flatMap { $0.allTabs }.first { $0.webView === webView }
    }

    /// The profile whose decisions apply to `tab`. A Peek belongs to the current Space.
    func profileID(for tab: BrowserTab) -> UUID? {
        if let profile = state.profile(containing: tab) { return profile.id }
        return tab === state.peekTab ? state.currentProfile?.id : nil
    }

    /// Ends any prompt for this web view (navigation, tab closed) and refuses its queued ones.
    func cancelPending(for webView: WKWebView) {
        let id = ObjectIdentifier(webView)
        generation[id, default: 0] += 1
        state.permissionBridge.stopScreenShare(for: webView)
        if let alert = activeAlerts[id], let parent = alert.window.sheetParent {
            parent.endSheet(alert.window, returnCode: .abort)
        }
    }

    func request(_ kinds: [SitePermission], webView: WKWebView, origin: String, host: String) async -> PermissionOutcome {
        permissionLog.notice("request \(kinds.map(\.rawValue).joined(separator: ","), privacy: .public) from \(origin, privacy: .public)")
        guard let tab = tab(owning: webView), let profile = profileID(for: tab) else {
            permissionLog.error("denied: no tab/profile owns this web view")
            return .denied
        }
        let id = ObjectIdentifier(webView)
        let startGeneration = generation[id, default: 0]

        // One prompt at a time per page; repeated requests wait, then see the saved answer.
        while busy.contains(id) {
            try? await Task.sleep(for: .milliseconds(80))
            if generation[id, default: 0] != startGeneration { return .dismissed }
        }
        busy.insert(id)
        defer { busy.remove(id) }
        if generation[id, default: 0] != startGeneration { return .dismissed }

        let store = state.sitePermissions
        if kinds.contains(where: { store.decision($0, origin: origin, profile: profile) == .deny }) { return .denied }

        let undecided = kinds.filter { store.decision($0, origin: origin, profile: profile) == nil }
        if !undecided.isEmpty {
            guard let window = webView.window else {
                permissionLog.error("dismissed: web view has no window to show a prompt in")
                return .dismissed
            }
            let answer = await ask(undecided, host: host, window: window, key: id)
            if generation[id, default: 0] != startGeneration { return .dismissed }
            switch answer {
            case .aborted: return .dismissed
            case .deny(let remember):
                // A private tab's answers last only for this session.
                if remember && !tab.isPrivate { undecided.forEach { store.set(.deny, for: $0, origin: origin, profile: profile) } }
                return .denied
            case .allow(let remember):
                undecided.forEach {
                    if remember && !tab.isPrivate { store.set(.allow, for: $0, origin: origin, profile: profile) }
                    else { store.allowForSession($0, origin: origin, profile: profile) }
                }
            }
        }

        // Allowed by the user; now macOS has its say.
        for kind in kinds {
            var access = SystemAccess.status(kind)
            if access == .notDetermined, kind != .location { access = await SystemAccess.request(kind) }
            if access == .denied || access == .restricted {
                if let window = webView.window { await explainSystemBlock(kind, access: access, window: window) }
                return .systemBlocked
            }
            if access == .notDetermined, kind != .location { return .systemBlocked }
        }
        if generation[id, default: 0] != startGeneration { return .dismissed }
        return .granted
    }

    private enum Answer { case allow(remember: Bool), deny(remember: Bool), aborted }

    private func ask(_ kinds: [SitePermission], host: String, window: NSWindow, key: ObjectIdentifier) async -> Answer {
        let alert = NSAlert()
        let what = kinds.map(\.promptVerb).joined(separator: " and ")
        alert.messageText = "“\(host)” wants to \(what)"
        alert.informativeText = "You can change this anytime from the site controls in the sidebar."
        alert.icon = NSImage(systemSymbolName: kinds[0].symbol, accessibilityDescription: nil)
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Don’t Allow")
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "Remember my choice for this site"
        alert.suppressionButton?.state = .on
        alert.buttons.first?.setAccessibilityIdentifier("permission-allow")
        alert.buttons.last?.setAccessibilityIdentifier("permission-deny")
        activeAlerts[key] = alert
        let response: NSApplication.ModalResponse = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        activeAlerts[key] = nil
        let remember = alert.suppressionButton?.state == .on
        switch response {
        case .alertFirstButtonReturn: return .allow(remember: remember)
        case .alertSecondButtonReturn: return .deny(remember: remember)
        default: return .aborted
        }
    }

    private func explainSystemBlock(_ kind: SitePermission, access: SystemAccess, window: NSWindow) async {
        let alert = NSAlert()
        alert.messageText = "\(kind.title) is turned off for ArcX in macOS"
        alert.informativeText = access == .restricted
            ? "A restriction on this Mac (such as a device profile) blocks \(kind.title.lowercased()) access, so no website can use it."
            : "Allowing the site isn’t enough: macOS decides first. Open System Settings › Privacy & Security › \(kind == .notifications ? "Notifications" : kind.title), turn on ArcX, then try again."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        let response: NSApplication.ModalResponse = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        if response == .alertFirstButtonReturn { SystemAccess.openSettings(for: kind) }
    }
}

// MARK: - Page bridge (location, notifications) and notification delivery

/// Native end of the page shim. WebKit gives apps a delegate for camera and microphone only, so
/// `Notification` and `navigator.geolocation` are wrapped in the page: the wrapper asks this
/// handler first, and only calls the real geolocation (or posts a real macOS notification) when
/// ArcX says yes. This is a user-facing gate, not a security boundary against hostile page script;
/// WebKit and macOS still apply their own checks to the real APIs afterwards.
@MainActor
final class PermissionBridge: NSObject, WKScriptMessageHandlerWithReply, UNUserNotificationCenterDelegate {
    static let handlerName = "arcxPermission"
    unowned let state: BrowserState

    init(state: BrowserState) {
        self.state = state
        super.init()
        // Clicking a site's notification brings its tab forward.
        UNUserNotificationCenter.current().delegate = self
    }

    private(set) lazy var screenShares = ScreenShareCoordinator()

    func stopScreenShare(for webView: WKWebView) {
        screenShares.stop(for: webView)
    }

    func install(in controller: WKUserContentController) {
        controller.addUserScript(WKUserScript(source: Self.shim, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .page))
        controller.addScriptMessageHandler(self, contentWorld: .page, name: Self.handlerName)
    }

    private func secure(_ origin: WKSecurityOrigin) -> Bool {
        origin.protocol == "https" || origin.host == "localhost" || origin.host == "127.0.0.1"
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard let body = message.body as? [String: Any], let action = body["action"] as? String,
              let webView = message.webView, let tab = state.permissions.tab(owning: webView),
              let profile = state.permissions.profileID(for: tab) else { return ("denied", nil) }
        let origin = message.frameInfo.securityOrigin
        guard secure(origin) else { return ("denied", nil) }
        let key = SiteOrigin.key(scheme: origin.protocol, host: origin.host, port: origin.port)
        let store = state.sitePermissions

        switch action {
        case "status":
            return (Self.notificationString(store.decision(.notifications, origin: key, profile: profile)), nil)
        case "requestNotifications":
            let outcome = await state.permissions.request([.notifications], webView: webView, origin: key, host: origin.host)
            switch outcome {
            case .granted: return ("granted", nil)
            case .denied, .systemBlocked: return ("denied", nil)
            case .dismissed: return ("default", nil)
            }
        case "requestLocation":
            let outcome = await state.permissions.request([.location], webView: webView, origin: key, host: origin.host)
            return (outcome == .granted ? "granted" : "denied", nil)
        case "requestClipboard":
            let outcome = await state.permissions.request([.clipboard], webView: webView, origin: key, host: origin.host)
            return (outcome == .granted ? "granted" : "denied", nil)
        case "readClipboard":
            // Re-checked here: the page cannot read the pasteboard on a stale or forged "granted".
            guard store.decision(.clipboard, origin: key, profile: profile) == .allow else { return (nil, "denied") }
            let board = NSPasteboard.general
            return (["text": board.string(forType: .string) ?? "", "html": board.string(forType: .html) ?? ""], nil)
        case "requestScreen":
            guard store.decision(.screenSharing, origin: key, profile: profile) != .deny,
                  webView.window != nil, secure(origin) else { return (["state": "denied"], nil) }
            return (await screenShares.start(for: webView, host: origin.host), nil)
        case "stopScreen":
            stopScreenShare(for: webView)
            return ("stopped", nil)
        case "notify":
            guard store.decision(.notifications, origin: key, profile: profile) == .allow,
                  SystemAccess.status(.notifications) == .authorized else { return (nil, nil) }
            // Focus holds website notifications back (the page is told it wasn't shown).
            if state.focus.isActive(), state.focus.silencesNotifications { return (nil, nil) }
            post(body, tab: tab, host: origin.host, origin: key)
            return ("shown", nil)
        default:
            return (nil, "unknown action")
        }
    }

    private static func notificationString(_ decision: SiteDecision?) -> String {
        switch decision {
        case .allow: return "granted"
        case .deny: return "denied"
        case nil: return "default"
        }
    }

    private func post(_ body: [String: Any], tab: BrowserTab, host: String, origin: String) {
        let content = UNMutableNotificationContent()
        content.title = String((body["title"] as? String ?? "").prefix(120))
        content.body = String((body["body"] as? String ?? "").prefix(400))
        content.subtitle = host
        content.userInfo = ["tabID": tab.id.uuidString]
        let tag = body["tag"] as? String ?? ""
        // The same tag replaces the earlier notification, as the Notification API specifies.
        let identifier = tag.isEmpty ? UUID().uuidString : "\(origin)#\(tag)"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    /// Tells open pages from this site that the saved notification answer changed.
    func pushNotificationState(to webView: WKWebView, decision: SiteDecision?) {
        let value = Self.notificationString(decision)
        webView.evaluateJavaScript("window.__arcxNP && window.__arcxNP('\(value)')", in: nil, in: .page, completionHandler: nil)
    }

    // UNUserNotificationCenterDelegate

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let raw = response.notification.request.content.userInfo["tabID"] as? String,
              let id = UUID(uuidString: raw) else { return }
        await MainActor.run {
            NSApp.activate()
            if let tab = state.tab(withID: id) { state.select(tab) }
        }
    }

    // The page-world shim: Notification + geolocation gate.
    static let shim = """
    (() => {
      if (window.__arcxShim) return;
      Object.defineProperty(window, '__arcxShim', { value: true });
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(handlerName);
      if (!handler) return;
      const ask = (action, extra) => handler.postMessage(Object.assign({ action }, extra || {}));
      const secure = window.isSecureContext;

      if (secure && !window.__arcxNotif) {
        let perm = 'default';
        ask('status').then(v => { perm = v; }).catch(() => {});
        Object.defineProperty(window, '__arcxNP', { value: v => { perm = v; } });
        class ArcXNotification extends EventTarget {
          constructor(title, options) {
            super();
            const o = options || {};
            this.title = String(title); this.body = o.body ? String(o.body) : ''; this.tag = o.tag ? String(o.tag) : '';
            this.onclick = this.onshow = this.onclose = this.onerror = null;
            if (perm === 'granted') {
              ask('notify', { title: this.title, body: this.body, tag: this.tag })
                .then(r => { if (r === 'shown') this.dispatchEvent(new Event('show')); else this.dispatchEvent(new Event('error')); })
                .catch(() => this.dispatchEvent(new Event('error')));
            } else {
              queueMicrotask(() => this.dispatchEvent(new Event('error')));
            }
          }
          close() {}
          static get permission() { return perm; }
          static requestPermission(callback) {
            return ask('requestNotifications').then(v => { perm = v; if (callback) callback(v); return v; });
          }
        }
        Object.defineProperty(window, '__arcxNotif', { value: true });
        Object.defineProperty(window, 'Notification', { value: ArcXNotification, configurable: true, writable: true });
      }

      const md = navigator.mediaDevices;
      if (secure && md && !window.__arcxScreen) {
        Object.defineProperty(window, '__arcxScreen', { value: true });
        Object.defineProperty(md, 'getDisplayMedia', { configurable: true, writable: true, value: async () => {
          const r = await ask('requestScreen');
          if (!r || r.state !== 'granted') throw new DOMException('Permission denied', 'NotAllowedError');
          const canvas = document.createElement('canvas'); canvas.width = r.width; canvas.height = r.height;
          const ctx = canvas.getContext('2d');
          const stream = canvas.captureStream(15);
          const track = stream.getVideoTracks()[0];
          const realStop = track.stop.bind(track);
          let ended = false;
          const finish = (native) => { if (ended) return; ended = true; realStop(); if (!native) ask('stopScreen').catch(() => {}); track.dispatchEvent(new Event('ended')); };
          track.stop = () => finish(false);
          window.__arcxScreenEnded = () => finish(true);
          window.__arcxScreenFrame = async (b64) => {
            if (ended) return;
            const bytes = Uint8Array.from(atob(b64), c => c.charCodeAt(0));
            const bmp = await createImageBitmap(new Blob([bytes], { type: 'image/jpeg' }));
            if (canvas.width !== bmp.width || canvas.height !== bmp.height) { canvas.width = bmp.width; canvas.height = bmp.height; }
            ctx.drawImage(bmp, 0, 0); bmp.close();
          };
          return stream;
        } });
      }

      const clip = navigator.clipboard;
      if (secure && clip) {
        const read = async () => {
          if (!document.hasFocus()) throw new DOMException('Document is not focused', 'NotAllowedError');
          if (await ask('requestClipboard') !== 'granted') throw new DOMException('Read permission denied', 'NotAllowedError');
          return ask('readClipboard');
        };
        Object.defineProperty(clip, 'readText', { configurable: true, writable: true, value: async () => (await read()).text });
        Object.defineProperty(clip, 'read', { configurable: true, writable: true, value: async () => {
          const c = await read(); const parts = {};
          parts['text/plain'] = new Blob([c.text], { type: 'text/plain' });
          if (c.html) parts['text/html'] = new Blob([c.html], { type: 'text/html' });
          return [new ClipboardItem(parts)];
        } });
      }

      const geo = navigator.geolocation;
      if (secure && geo) {
        const realGet = geo.getCurrentPosition.bind(geo), realWatch = geo.watchPosition.bind(geo), realClear = geo.clearWatch.bind(geo);
        const denied = e => { if (e) e({ code: 1, message: 'User denied Geolocation', PERMISSION_DENIED: 1, POSITION_UNAVAILABLE: 2, TIMEOUT: 3 }); };
        const gate = () => ask('requestLocation').then(v => v === 'granted').catch(() => false);
        let next = 0; const watches = new Map();
        Object.defineProperty(geo, 'getCurrentPosition', { configurable: true, writable: true,
          value: (ok, fail, opts) => { gate().then(g => g ? realGet(ok, fail, opts) : denied(fail)); } });
        Object.defineProperty(geo, 'watchPosition', { configurable: true, writable: true,
          value: (ok, fail, opts) => {
            const id = ++next; watches.set(id, null);
            gate().then(g => { if (!watches.has(id)) return; if (g) watches.set(id, realWatch(ok, fail, opts)); else { watches.delete(id); denied(fail); } });
            return id;
          } });
        Object.defineProperty(geo, 'clearWatch', { configurable: true, writable: true,
          value: id => { const real = watches.get(id); watches.delete(id); if (real != null) realClear(real); } });
      }
    })();
    """
}
