import Foundation
import Network

/// One proxy for all of Wren's browsing (every profile and private tabs). WebKit sends page
/// traffic through it; Wren's own update check and Summaries requests don't use it. The address is
/// kept in preferences, the password (if any) in the Keychain. Wren doesn't run or supply a proxy:
/// it only points WebKit at the one the user enters.
struct ProxySettings: Equatable {
    enum Kind: String, CaseIterable, Identifiable {
        case socks5, http
        var id: String { rawValue }
        var label: String { self == .socks5 ? "SOCKS5" : "HTTP (CONNECT)" }
    }

    static let enabledKey = "proxyEnabled"
    static let kindKey = "proxyKind"
    static let hostKey = "proxyHost"
    static let portKey = "proxyPort"
    static let usernameKey = "proxyUsername"
    static let keychainService = "Wren Proxy"
    static let keychainAccount = "proxy"

    var enabled = false
    var kind: Kind = .socks5
    var host = ""
    var port = 0
    var username = ""

    var trimmedHost: String { host.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A host and a valid port have been entered, so the proxy can be switched on.
    var isUsable: Bool { !trimmedHost.isEmpty && (1...65_535).contains(port) }

    /// What the toggle shows: "SOCKS5 proxy.example.com:1080".
    var summary: String { "\(kind.label) \(trimmedHost):\(port)" }

    static func load(_ defaults: UserDefaults) -> ProxySettings {
        var settings = ProxySettings()
        settings.enabled = defaults.bool(forKey: enabledKey)
        settings.kind = defaults.string(forKey: kindKey).flatMap(Kind.init(rawValue:)) ?? .socks5
        settings.host = defaults.string(forKey: hostKey) ?? ""
        settings.port = defaults.integer(forKey: portKey)
        settings.username = defaults.string(forKey: usernameKey) ?? ""
        return settings
    }

    func save(to defaults: UserDefaults) {
        defaults.set(enabled, forKey: Self.enabledKey)
        defaults.set(kind.rawValue, forKey: Self.kindKey)
        defaults.set(trimmedHost, forKey: Self.hostKey)
        defaults.set(port, forKey: Self.portKey)
        defaults.set(username, forKey: Self.usernameKey)
    }

    static func storedPassword() -> String? {
        KeychainStore.genericPassword(service: keychainService, account: keychainAccount)
            .flatMap { String(data: $0, encoding: .utf8) }
    }

    static func storePassword(_ password: String) {
        if password.isEmpty {
            KeychainStore.deleteGenericPassword(service: keychainService, account: keychainAccount)
        } else {
            try? KeychainStore.saveGenericPassword(service: keychainService, account: keychainAccount, data: Data(password.utf8))
        }
    }

    /// The configuration WebKit's data stores take. Empty (a direct connection) unless the proxy is
    /// switched on and usable. There is no fallback to a direct connection when the proxy fails.
    func configurations() -> [ProxyConfiguration] {
        guard enabled, isUsable, let port = NWEndpoint.Port(rawValue: UInt16(port)) else { return [] }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(trimmedHost), port: port)
        let configuration: ProxyConfiguration
        switch kind {
        case .socks5: configuration = ProxyConfiguration(socksv5Proxy: endpoint)
        case .http: configuration = ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: nil)
        }
        if !username.isEmpty, let password = Self.storedPassword() {
            configuration.applyCredential(username: username, password: password)
        }
        configuration.allowFailover = false
        return [configuration]
    }
}

/// "Test": can Wren open a connection to the proxy's address? Contacts only the proxy itself.
enum ProxyCheck {
    static func canReach(host: String, port: Int, timeout: TimeInterval = 5) async -> Bool {
        guard let port = NWEndpoint.Port(rawValue: UInt16(clamping: port)), !host.isEmpty else { return false }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        return await withCheckedContinuation { continuation in
            let finished = FinishOnce()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if finished.claim() { connection.cancel(); continuation.resume(returning: true) }
                case .failed, .cancelled:
                    if finished.claim() { continuation.resume(returning: false) }
                default:
                    break
                }
            }
            connection.start(queue: .global(qos: .userInitiated))
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if finished.claim() { connection.cancel(); continuation.resume(returning: false) }
            }
        }
    }

    private final class FinishOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool {
            lock.lock(); defer { lock.unlock() }
            if done { return false }
            done = true
            return true
        }
    }
}
