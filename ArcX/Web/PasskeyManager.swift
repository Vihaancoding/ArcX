import AppKit
import CryptoKit
import LocalAuthentication
import Security
import WebKit

/// ArcX's own passkey authenticator.
///
/// WebKit only lets a third-party browser use the system's passkeys with Apple's restricted Web
/// Browser Public Key Credential entitlement, which a "Sign to Run Locally" build can't carry.
/// So, like a password manager's browser extension, ArcX answers `navigator.credentials.create()`
/// and `.get()` for passkeys itself: keys are made on this Mac (Secure Enclave when available),
/// each use is confirmed with Touch ID or the Mac's password, and the responses are standard
/// WebAuthn ("none" attestation, ES256), so sites verify them like any other passkey.
///
/// Security rests on the native side: the origin comes from WebKit's `WKFrameInfo`, never from
/// the page; the RP ID must be that origin's host or a parent domain; client data is built here;
/// and nothing is signed without the user confirming. A page calling the handler directly can do
/// no more than calling `navigator.credentials`. Builds that do have the entitlement skip all this
/// and use WebKit's own passkey support.
@MainActor
final class PasskeyManager: NSObject, WKScriptMessageHandlerWithReply {
    nonisolated static let entitlement = "com.apple.developer.web-browser.public-key-credential"
    static let handlerName = "arcxPasskeys"

    /// True when this build is signed with Apple's browser passkey entitlement.
    nonisolated static let systemPasskeysAvailable: Bool = {
        guard let task = SecTaskCreateFromSelf(kCFAllocatorDefault) else { return false }
        return (SecTaskCopyValueForEntitlement(task, entitlement as CFString, nil) as? Bool) == true
    }()

    /// One passkey sheet at a time, like Safari.
    private var busy = false

    func install(in controller: WKUserContentController) {
        guard !Self.systemPasskeysAvailable else { return }
        controller.addUserScript(WKUserScript(source: Self.script, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .page))
        controller.addScriptMessageHandler(self, contentWorld: .page, name: Self.handlerName)
    }

    func uninstall(from controller: WKUserContentController) {
        controller.removeScriptMessageHandler(forName: Self.handlerName, contentWorld: .page)
    }

    // MARK: Errors

    /// Becomes a `DOMException` with this name in the page.
    struct Failure: Error {
        let name: String
        let message: String

        static func notAllowed(_ message: String) -> Failure { Failure(name: "NotAllowedError", message: message) }
        static func security(_ message: String) -> Failure { Failure(name: "SecurityError", message: message) }
    }

    // MARK: WKScriptMessageHandlerWithReply

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) async -> (Any?, String?) {
        do {
            return (try await handle(message), nil)
        } catch let failure as Failure {
            return (nil, failure.name + ":" + failure.message)
        } catch {
            return (nil, "NotAllowedError:" + error.localizedDescription)
        }
    }

    private func handle(_ message: WKScriptMessage) async throws -> [String: Any] {
        guard let body = message.body as? [String: Any], let operation = body["op"] as? String else {
            throw Failure(name: "NotSupportedError", message: "Unknown passkey request.")
        }
        let origin = message.frameInfo.securityOrigin
        let scheme = origin.protocol.lowercased()
        let host = origin.host.lowercased()
        guard scheme == "https" || (scheme == "http" && host == "localhost") else {
            throw Failure.security("Passkeys only work on secure (https) pages.")
        }
        // Without a permissions policy, WebAuthn isn't allowed in frames from another site.
        if !message.frameInfo.isMainFrame {
            guard let top = message.webView?.url, top.scheme?.lowercased() == scheme, top.host()?.lowercased() == host else {
                throw Failure.notAllowed("Passkeys can’t be used from an embedded frame of another site.")
            }
        }
        let originString = "\(scheme)://\(host)" + (origin.port != 0 ? ":\(origin.port)" : "")

        guard !busy else { throw Failure.notAllowed("Another passkey request is already open.") }
        busy = true
        defer { busy = false }

        switch operation {
        case "create":
            return try await create(body, host: host, origin: originString, window: message.webView?.window)
        case "get":
            return try await get(body, host: host, origin: originString, window: message.webView?.window)
        default:
            throw Failure(name: "NotSupportedError", message: "Unknown passkey request.")
        }
    }

    // MARK: Create (registration)

    private func create(_ body: [String: Any], host: String, origin: String, window: NSWindow?) async throws -> [String: Any] {
        let rp = body["rp"] as? [String: Any] ?? [:]
        let rpID = ((rp["id"] as? String) ?? host).lowercased()
        guard WebAuthn.isValidRPID(rpID, forHost: host) else {
            throw Failure.security("“\(rpID)” isn’t a valid passkey domain for \(host).")
        }
        guard let user = body["user"] as? [String: Any],
              let userID = (user["id"] as? String).flatMap({ Data(base64URLEncoded: $0) }),
              (1...64).contains(userID.count),
              let challenge = (body["challenge"] as? String).flatMap({ Data(base64URLEncoded: $0) }) else {
            throw Failure(name: "DataError", message: "The passkey request is missing its user or challenge.")
        }
        let algorithms = (body["algs"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue }
        guard algorithms.isEmpty || algorithms.contains(WebAuthn.es256) else {
            throw Failure(name: "NotSupportedError", message: "ArcX passkeys use ES256, which this site doesn’t accept.")
        }

        let userName = user["name"] as? String ?? ""
        let displayName = user["displayName"] as? String ?? ""
        let account = userName.isEmpty ? displayName : userName

        let excluded = Set(body["exclude"] as? [String] ?? [])
        if PasskeyStore.passkeys(forRP: rpID).contains(where: { excluded.contains($0.id) }) {
            await inform(title: "You already have a passkey for \(rpID)",
                         text: "This account’s passkey is already saved in ArcX.", window: window)
            throw Failure(name: "InvalidStateError", message: "A passkey for this account is already saved.")
        }

        try await verifyUser(reason: "save a passkey for \(account.isEmpty ? rpID : "“\(account)” on \(rpID)")")

        let created = try PasskeyStore.create(rpID: rpID, userHandle: userID, userName: userName, displayName: displayName)
        let attested = WebAuthn.attestedCredentialData(credentialID: created.credentialID, publicKey: created.publicKey)
        let authenticatorData = WebAuthn.authenticatorData(
            rpID: rpID,
            flags: WebAuthn.flagUserPresent | WebAuthn.flagUserVerified | WebAuthn.flagAttestedData,
            attestedCredential: attested)
        let clientData = WebAuthn.clientDataJSON(type: "webauthn.create", challenge: challenge, origin: origin)
        return [
            "id": created.passkey.id,
            "clientDataJSON": clientData.base64URLEncodedString(),
            "attestationObject": WebAuthn.attestationObject(authenticatorData: authenticatorData).base64URLEncodedString(),
            "authenticatorData": authenticatorData.base64URLEncodedString(),
            "publicKey": created.publicKey.derRepresentation.base64URLEncodedString()
        ]
    }

    // MARK: Get (sign-in)

    private func get(_ body: [String: Any], host: String, origin: String, window: NSWindow?) async throws -> [String: Any] {
        let rpID = ((body["rpId"] as? String) ?? host).lowercased()
        guard WebAuthn.isValidRPID(rpID, forHost: host) else {
            throw Failure.security("“\(rpID)” isn’t a valid passkey domain for \(host).")
        }
        guard let challenge = (body["challenge"] as? String).flatMap({ Data(base64URLEncoded: $0) }) else {
            throw Failure(name: "DataError", message: "The passkey request is missing its challenge.")
        }
        let allowed = Set(body["allow"] as? [String] ?? [])
        var candidates = PasskeyStore.passkeys(forRP: rpID)
        if !allowed.isEmpty { candidates = candidates.filter { allowed.contains($0.id) } }

        guard !candidates.isEmpty else {
            await inform(title: "No ArcX passkey for \(rpID)",
                         text: "Passkeys saved in iCloud Keychain or on your phone can’t be used in ArcX. Sign in another way, then add a passkey in the site’s security settings and ArcX will keep it on this Mac.",
                         window: window)
            throw Failure.notAllowed("No passkey for this site is saved in ArcX.")
        }
        let passkey: Passkey
        if candidates.count == 1 {
            passkey = candidates[0]
        } else if let chosen = await choose(from: candidates, rpID: rpID, window: window) {
            passkey = chosen
        } else {
            throw Failure.notAllowed("The request was cancelled.")
        }

        let account = passkey.userName.isEmpty ? passkey.displayName : passkey.userName
        try await verifyUser(reason: "sign in to \(rpID)\(account.isEmpty ? "" : " as “\(account)”")")

        let authenticatorData = WebAuthn.authenticatorData(
            rpID: rpID, flags: WebAuthn.flagUserPresent | WebAuthn.flagUserVerified)
        let clientData = WebAuthn.clientDataJSON(type: "webauthn.get", challenge: challenge, origin: origin)
        var signed = authenticatorData
        signed.append(Data(SHA256.hash(data: clientData)))
        let signature = try PasskeyStore.sign(signed, with: passkey)
        return [
            "id": passkey.id,
            "clientDataJSON": clientData.base64URLEncodedString(),
            "authenticatorData": authenticatorData.base64URLEncodedString(),
            "signature": signature.base64URLEncodedString(),
            "userHandle": passkey.userHandle
        ]
    }

    // MARK: User interface

    /// Touch ID, or the Mac's password where there is no Touch ID. macOS shows
    /// "ArcX is trying to <reason>."
    private func verifyUser(reason: String) async throws {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            throw Failure.notAllowed("This Mac can’t confirm it’s you: \(error?.localizedDescription ?? "no Touch ID or password").")
        }
        do {
            _ = try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            throw Failure.notAllowed("The request was cancelled.")
        }
    }

    private func choose(from passkeys: [Passkey], rpID: String, window: NSWindow?) async -> Passkey? {
        let alert = NSAlert()
        alert.messageText = "Sign in to \(rpID) with a passkey"
        alert.informativeText = "Choose the account to use."
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        for passkey in passkeys {
            let name = passkey.userName.isEmpty ? passkey.displayName : passkey.userName
            popup.addItem(withTitle: name.isEmpty ? "(no name)" : name)
        }
        alert.accessoryView = popup
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Cancel")
        guard await present(alert, in: window) == .alertFirstButtonReturn else { return nil }
        return passkeys[max(0, popup.indexOfSelectedItem)]
    }

    private func inform(title: String, text: String, window: NSWindow?) async {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        _ = await present(alert, in: window)
    }

    private func present(_ alert: NSAlert, in window: NSWindow?) async -> NSApplication.ModalResponse {
        if let window {
            return await withCheckedContinuation { continuation in
                alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
            }
        }
        return alert.runModal()
    }

    // MARK: Page script (page world, document start)

    /// Replaces `navigator.credentials.create/get` for `publicKey` requests only; everything
    /// else goes to WebKit. Returned objects use the real WebAuthn prototypes, so
    /// `instanceof PublicKeyCredential` and libraries that read `rawId`, `response.*` or call
    /// `toJSON()` work.
    private static let script = """
    (() => {
      const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.arcxPasskeys;
      const container = navigator.credentials;
      const PKC = window.PublicKeyCredential;
      if (!handler || !container || !PKC) { return; }

      const toB64 = (source) => {
        const bytes = source instanceof ArrayBuffer ? new Uint8Array(source)
          : new Uint8Array(source.buffer, source.byteOffset, source.byteLength);
        let binary = '';
        for (let i = 0; i < bytes.length; i++) { binary += String.fromCharCode(bytes[i]); }
        return btoa(binary).replace(/\\+/g, '-').replace(/\\//g, '_').replace(/=+$/, '');
      };
      const fromB64 = (text) => {
        const binary = atob(text.replace(/-/g, '+').replace(/_/g, '/'));
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++) { bytes[i] = binary.charCodeAt(i); }
        return bytes.buffer;
      };
      const define = (target, values) => {
        for (const key of Object.keys(values)) {
          Object.defineProperty(target, key, { value: values[key], enumerable: true, configurable: true });
        }
        return target;
      };
      const proto = (name) => (window[name] && window[name].prototype) || Object.prototype;
      const aborted = () => new DOMException('The operation was aborted.', 'AbortError');
      const failure = (error) => {
        const text = String((error && error.message) || error || '');
        const split = text.indexOf(':');
        return split > 0 ? new DOMException(text.slice(split + 1), text.slice(0, split))
          : new DOMException('The operation either timed out or was not allowed.', 'NotAllowedError');
      };

      function run(options, payload) {
        const signal = options.signal;
        if (signal && signal.aborted) { return Promise.reject(aborted()); }
        const request = handler.postMessage(payload).catch((error) => { throw failure(error); });
        if (!signal) { return request; }
        return new Promise((resolve, reject) => {
          signal.addEventListener('abort', () => reject(aborted()), { once: true });
          request.then(resolve, reject);
        });
      }

      function credential(result, response, extensions, json) {
        return define(Object.create(PKC.prototype), {
          id: result.id,
          rawId: fromB64(result.id),
          type: 'public-key',
          authenticatorAttachment: 'platform',
          response,
          getClientExtensionResults: () => extensions,
          toJSON: () => ({ id: result.id, rawId: result.id, type: 'public-key', authenticatorAttachment: 'platform',
            clientExtensionResults: extensions, response: json })
        });
      }

      const originalCreate = container.create;
      const originalGet = container.get;

      const create = function (options) {
        if (!options || !options.publicKey) { return originalCreate.apply(this, arguments); }
        const key = options.publicKey;
        let payload;
        try {
          payload = {
            op: 'create',
            rp: { id: key.rp && key.rp.id, name: key.rp && key.rp.name },
            user: { id: toB64(key.user.id), name: key.user.name || '', displayName: key.user.displayName || '' },
            challenge: toB64(key.challenge),
            algs: (key.pubKeyCredParams || []).filter((p) => p.type === 'public-key').map((p) => p.alg),
            exclude: (key.excludeCredentials || []).map((c) => toB64(c.id))
          };
        } catch (error) {
          return Promise.reject(new TypeError('Invalid passkey creation options.'));
        }
        const extensions = key.extensions && key.extensions.credProps ? { credProps: { rk: true } } : {};
        return run(options, payload).then((result) => {
          const response = define(Object.create(proto('AuthenticatorAttestationResponse')), {
            clientDataJSON: fromB64(result.clientDataJSON),
            attestationObject: fromB64(result.attestationObject),
            getTransports: () => ['internal'],
            getAuthenticatorData: () => fromB64(result.authenticatorData),
            getPublicKey: () => fromB64(result.publicKey),
            getPublicKeyAlgorithm: () => -7
          });
          return credential(result, response, extensions, {
            clientDataJSON: result.clientDataJSON, attestationObject: result.attestationObject,
            authenticatorData: result.authenticatorData, transports: ['internal'],
            publicKey: result.publicKey, publicKeyAlgorithm: -7
          });
        });
      };

      const get = function (options) {
        if (!options || !options.publicKey) { return originalGet.apply(this, arguments); }
        if (options.mediation === 'conditional') {
          // ArcX has no passkey autofill: wait like a browser with nothing to offer, until aborted.
          return new Promise((resolve, reject) => {
            if (options.signal) { options.signal.addEventListener('abort', () => reject(aborted()), { once: true }); }
          });
        }
        const key = options.publicKey;
        let payload;
        try {
          payload = {
            op: 'get',
            rpId: key.rpId,
            challenge: toB64(key.challenge),
            allow: (key.allowCredentials || []).map((c) => toB64(c.id))
          };
        } catch (error) {
          return Promise.reject(new TypeError('Invalid passkey request options.'));
        }
        return run(options, payload).then((result) => {
          const response = define(Object.create(proto('AuthenticatorAssertionResponse')), {
            clientDataJSON: fromB64(result.clientDataJSON),
            authenticatorData: fromB64(result.authenticatorData),
            signature: fromB64(result.signature),
            userHandle: result.userHandle ? fromB64(result.userHandle) : null
          });
          return credential(result, response, {}, {
            clientDataJSON: result.clientDataJSON, authenticatorData: result.authenticatorData,
            signature: result.signature, userHandle: result.userHandle || null
          });
        });
      };

      const replace = (target, name, value) => {
        try { Object.defineProperty(target, name, { value, configurable: true, writable: true }); } catch (e) {}
      };
      replace(container, 'create', create);
      replace(container, 'get', get);
      replace(PKC, 'isUserVerifyingPlatformAuthenticatorAvailable', () => Promise.resolve(true));
      replace(PKC, 'isConditionalMediationAvailable', () => Promise.resolve(false));
      if (typeof PKC.getClientCapabilities === 'function') {
        const capabilities = PKC.getClientCapabilities;
        replace(PKC, 'getClientCapabilities', () => capabilities.call(PKC).catch(() => ({})).then((caps) =>
          Object.assign({}, caps, {
            conditionalCreate: false, conditionalGet: false, hybridTransport: false,
            passkeyPlatformAuthenticator: true, userVerifyingPlatformAuthenticator: true
          })));
      }
    })();
    """
}
