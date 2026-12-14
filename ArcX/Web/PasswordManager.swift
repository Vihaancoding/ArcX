import Foundation
import WebKit

/// A sign-in the user just submitted, waiting for "Save" / "Not Now" / "Never".
struct PasswordPrompt: Identifiable {
    let id = UUID()
    let host: String
    var username: String
    let password: String
    let secure: Bool
    /// The account is already saved with a different password.
    let isUpdate: Bool
}

/// Saves passwords to the login Keychain when a sign-in form is submitted, and offers saved
/// accounts under sign-in fields.
///
/// The script runs in its own `WKContentWorld`, so pages can't see its variables or its message
/// handler, and the account list is drawn in a closed shadow root. Passwords only reach a page
/// after the user clicks an account, and only for the frame's own origin (taken from WebKit's
/// `WKFrameInfo`, never from the page). Turned off, nothing is injected at all.
@MainActor
final class PasswordManager: NSObject, WKScriptMessageHandlerWithReply {
    nonisolated static let enabledKey = "passwordsEnabled"
    nonisolated static let neverSaveKey = "passwordsNeverSave"
    static let handlerName = "arcxPasswords"
    static let world = WKContentWorld.world(name: "ArcXPasswords")

    weak var state: BrowserState?

    /// Username typed on the first step of a two-step sign-in (email page, then password page).
    private var identifiers: [String: (username: String, date: Date)] = [:]

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    var neverSaveHosts: [String] {
        UserDefaults.standard.stringArray(forKey: Self.neverSaveKey) ?? []
    }

    func install(in controller: WKUserContentController) {
        guard isEnabled else { return }
        controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentEnd,
                                              forMainFrameOnly: false, in: Self.world))
        controller.addScriptMessageHandler(self, contentWorld: Self.world, name: Self.handlerName)
    }

    /// Adds or removes the script on live web views after the setting changes (applies on next load).
    func apply(to webViews: [WKWebView]) {
        for webView in webViews {
            let controller = webView.configuration.userContentController
            // WebKit can only remove every script at once, so keep the other features' scripts.
            let others = controller.userScripts.filter { $0.source != Self.script }
            controller.removeAllUserScripts()
            others.forEach(controller.addUserScript)
            controller.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: Self.world)
            install(in: controller)
        }
    }

    // MARK: Prompt actions

    func save(_ prompt: PasswordPrompt) {
        let server = KeychainStore.accounts(forHost: prompt.host, secure: prompt.secure)
            .first { $0.account == prompt.username }?.server ?? prompt.host
        try? KeychainStore.savePassword(server: server, account: prompt.username, password: Data(prompt.password.utf8),
                                        secure: prompt.secure, description: KeychainStore.savedDescription)
    }

    func neverSave(for host: String) {
        var hosts = neverSaveHosts
        guard !hosts.contains(host) else { return }
        hosts.append(host)
        UserDefaults.standard.set(hosts.sorted(), forKey: Self.neverSaveKey)
    }

    func allowSaving(for host: String) {
        UserDefaults.standard.set(neverSaveHosts.filter { $0 != host }, forKey: Self.neverSaveKey)
    }

    // MARK: WKScriptMessageHandlerWithReply

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard isEnabled, let body = message.body as? [String: Any], let type = body["type"] as? String else {
            return (nil, nil)
        }
        let origin = message.frameInfo.securityOrigin
        let scheme = origin.protocol.lowercased()
        let host = origin.host.lowercased()
        guard scheme == "https" || scheme == "http", !host.isEmpty else { return (nil, nil) }
        let secure = scheme == "https"

        switch type {
        case "accounts":
            return (KeychainStore.accounts(forHost: host, secure: secure).map(\.account), nil)
        case "fill":
            guard let account = body["username"] as? String else { return (nil, nil) }
            return (KeychainStore.password(forHost: host, account: account, secure: secure), nil)
        case "identifier":
            if let username = body["username"] as? String, !username.isEmpty {
                identifiers[host] = (username, Date())
            }
            return (nil, nil)
        case "save":
            offerToSave(body, host: host, secure: secure, webView: message.webView)
            return (nil, nil)
        default:
            return (nil, nil)
        }
    }

    private func offerToSave(_ body: [String: Any], host: String, secure: Bool, webView: WKWebView?) {
        guard let password = body["password"] as? String, !password.isEmpty,
              !neverSaveHosts.contains(host),
              let tab = state?.tab(showing: webView) else { return }
        var username = (body["username"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if username.isEmpty, let first = identifiers[host], Date().timeIntervalSince(first.date) < 600 {
            username = first.username
        }
        let saved = KeychainStore.password(forHost: host, account: username, secure: secure)
        guard saved != password else { return }
        tab.passwordPrompt = PasswordPrompt(host: host, username: username, password: password,
                                            secure: secure, isUpdate: saved != nil)
    }

    // MARK: Page script (isolated content world)

    private static let script = """
    (() => {
      if (window.__arcxPasswords) { return; }
      window.__arcxPasswords = true;
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.arcxPasswords;
      if (!handler) { return; }
      const valueSetter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;

      const isInput = (el) => el instanceof HTMLInputElement;
      const isPassword = (el) => isInput(el) && el.type === 'password';
      const isUsername = (el) => isInput(el) && ['text', 'email', 'tel'].includes(el.type) && el.autocomplete !== 'one-time-code';
      const tagged = (el) => /username|email/.test(el.autocomplete || '');
      const looksLikeIdentifier = (el) => tagged(el) || el.type === 'email' ||
        /user|mail|login|account|ident/i.test((el.name || '') + ' ' + (el.id || ''));
      const visible = (el) => {
        if (!el || el.disabled) { return false; }
        const rect = el.getBoundingClientRect();
        return rect.width > 0 && rect.height > 0 && getComputedStyle(el).visibility !== 'hidden';
      };
      const scopeOf = (el) => el.form || (el.closest && el.closest('form')) || document;
      const inputs = (scope) => Array.from(scope.querySelectorAll('input')).filter(visible);
      const passwordFields = (scope) => inputs(scope).filter(isPassword);

      function usernameFor(scope, password) {
        const all = inputs(scope);
        const marked = all.find((el) => isUsername(el) && tagged(el));
        if (marked) { return marked; }
        const end = password ? all.indexOf(password) : all.length;
        for (let i = end - 1; i >= 0; i--) {
          if (isUsername(all[i])) { return all[i]; }
        }
        return null;
      }

      // Saving: on submit, submit-button clicks and Enter.
      let lastSent = '';
      function capture(scope) {
        const filled = passwordFields(scope).filter((el) => el.value);
        if (!filled.length) {
          const user = scope === document ? null : usernameFor(scope, null);
          if (user && user.value && looksLikeIdentifier(user)) {
            handler.postMessage({ type: 'identifier', username: user.value });
          }
          return;
        }
        const password = filled.find((el) => el.autocomplete === 'new-password') || (filled.length === 3 ? filled[1] : filled[0]);
        const user = usernameFor(scope, filled[0]);
        const username = user ? user.value : '';
        const key = username + '\\u001f' + password.value;
        if (key === lastSent) { return; }
        lastSent = key;
        accounts = null;
        handler.postMessage({ type: 'save', username, password: password.value });
      }

      document.addEventListener('submit', (event) => capture(event.target), true);
      document.addEventListener('click', (event) => {
        const button = event.target.closest && event.target.closest('button, input[type=submit], input[type=image], [role=button]');
        if (!button) { return; }
        const scope = scopeOf(button);
        if (scope !== document || passwordFields(scope).some((el) => el.value)) { capture(scope); }
      }, true);
      document.addEventListener('keydown', (event) => {
        if (event.key !== 'Enter' || !isInput(event.target)) { return; }
        const scope = scopeOf(event.target);
        if (isPassword(event.target) || passwordFields(scope).some((el) => el.value)) { capture(scope); }
      }, true);

      // Autofill: a list of saved accounts under the focused sign-in field.
      let accounts = null;
      const savedAccounts = () => accounts || (accounts = handler.postMessage({ type: 'accounts' })
        .then((list) => Array.isArray(list) ? list : [])
        .catch(() => []));

      function loginFields(el) {
        if (!isInput(el)) { return null; }
        const scope = scopeOf(el);
        if (isPassword(el)) {
          if (el.autocomplete === 'new-password') { return null; }
          return { password: el, username: usernameFor(scope, el) };
        }
        if (!isUsername(el)) { return null; }
        const password = passwordFields(scope).find((p) => p.autocomplete !== 'new-password') || null;
        if (password) { return usernameFor(scope, password) === el ? { password, username: el } : null; }
        return (tagged(el) || (scope !== document && looksLikeIdentifier(el))) ? { password: null, username: el } : null;
      }

      let menu = null;
      let anchor = null;
      let filling = false;

      function hide() {
        if (menu) { menu.remove(); }
        menu = null;
        anchor = null;
      }

      function fill(input, value) {
        if (!input) { return; }
        input.focus();
        valueSetter.call(input, value);
        input.dispatchEvent(new Event('input', { bubbles: true }));
        input.dispatchEvent(new Event('change', { bubbles: true }));
      }

      async function choose(fields, account) {
        const password = await handler.postMessage({ type: 'fill', username: account });
        hide();
        filling = true;
        try {
          if (fields.username) { fill(fields.username, account); }
          if (fields.password && typeof password === 'string') { fill(fields.password, password); }
        } finally {
          filling = false;
        }
      }

      async function show(el) {
        const fields = loginFields(el);
        if (!fields) { return; }
        const list = await savedAccounts();
        if (!list.length || document.activeElement !== el || anchor === el) { return; }
        hide();
        anchor = el;
        const rect = el.getBoundingClientRect();
        menu = document.createElement('arcx-autofill');
        menu.style.cssText = 'all: initial; position: fixed; z-index: 2147483647; left: ' + Math.max(4, rect.left) +
          'px; top: ' + (rect.bottom + 4) + 'px;';
        const root = menu.attachShadow({ mode: 'closed' });
        const style = document.createElement('style');
        style.textContent = `
          .menu { font: 13px -apple-system, system-ui, sans-serif; min-width: ${Math.max(220, Math.min(rect.width, 360))}px;
            max-width: 360px; padding: 4px; border-radius: 10px; background: rgba(252, 252, 252, 0.97); color: #1f1f1f;
            box-shadow: 0 8px 28px rgba(0, 0, 0, 0.18), 0 0 0 0.5px rgba(0, 0, 0, 0.12); }
          .title { font-size: 11px; font-weight: 600; color: #8a8a8e; padding: 4px 8px 2px; }
          button { all: unset; box-sizing: border-box; display: flex; align-items: center; gap: 8px; width: 100%;
            padding: 6px 8px; border-radius: 7px; cursor: default; overflow: hidden; }
          button:hover, button:focus-visible { background: rgba(124, 92, 255, 0.14); }
          .key { color: #7C5CFF; font-size: 12px; }
          .name { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
          @media (prefers-color-scheme: dark) {
            .menu { background: rgba(44, 44, 46, 0.97); color: #eeeeee;
              box-shadow: 0 8px 28px rgba(0, 0, 0, 0.5), 0 0 0 0.5px rgba(255, 255, 255, 0.12); }
            button:hover, button:focus-visible { background: rgba(124, 92, 255, 0.3); }
          }`;
        const box = document.createElement('div');
        box.className = 'menu';
        const title = document.createElement('div');
        title.className = 'title';
        title.textContent = 'ArcX Passwords';
        box.appendChild(title);
        for (const account of list) {
          const button = document.createElement('button');
          const key = document.createElement('span');
          key.className = 'key';
          key.textContent = '\\u{1F511}';
          const name = document.createElement('span');
          name.className = 'name';
          name.textContent = account || '(no username)';
          button.append(key, name);
          // Keep focus in the field, and only accept real clicks.
          button.addEventListener('mousedown', (event) => event.preventDefault());
          button.addEventListener('click', (event) => {
            event.preventDefault();
            event.stopPropagation();
            if (event.isTrusted) { choose(fields, account); }
          });
          box.appendChild(button);
        }
        root.append(style, box);
        document.documentElement.appendChild(menu);
      }

      document.addEventListener('focusin', (event) => { if (!filling) { show(event.target); } }, true);
      document.addEventListener('mousedown', (event) => {
        if (menu && event.target === menu) { return; }
        if (event.target === anchor) { return; }
        hide();
        if (isInput(event.target) && event.target === document.activeElement) { show(event.target); }
      }, true);
      document.addEventListener('focusout', () => setTimeout(() => {
        if (anchor && document.activeElement !== anchor) { hide(); }
      }, 0), true);
      document.addEventListener('keydown', (event) => { if (event.key === 'Escape') { hide(); } }, true);
      document.addEventListener('input', (event) => { if (!filling && event.target === anchor) { hide(); } }, true);
      window.addEventListener('scroll', hide, true);
      window.addEventListener('resize', hide);
      if (document.activeElement) { show(document.activeElement); }
    })();
    """
}
