import Foundation
import Security

/// A speed bump for sites you chose to make hard to open. A gated site shows a gate page instead of
/// loading; there are three ways through (wait, finish something you set earlier, or persuade the
/// judge), and each opens that site for a while. Unlocks live in memory only: restarting ArcX locks
/// the sites again.
@MainActor
final class SiteGate: ObservableObject {
    nonisolated static let enabledKey = "gateEnabled"
    nonisolated static let domainsKey = "gateDomains"
    nonisolated static let waitKey = "gateWaitSeconds"
    nonisolated static let unlockKey = "gateUnlockMinutes"
    nonisolated static let useAIKey = "gateUseAI"
    nonisolated static let useOllamaKey = "gateUseOllama"
    nonisolated static let ollamaModelKey = "gateOllamaModel"
    nonisolated static let apiBaseKey = "gateAPIBase"
    nonisolated static let apiModelKey = "gateAPIModel"

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.enabledKey) } }
    @Published private(set) var domains: [String]
    @Published var waitSeconds: Int { didSet { defaults.set(waitSeconds, forKey: Self.waitKey) } }
    @Published var unlockMinutes: Int { didSet { defaults.set(unlockMinutes, forKey: Self.unlockKey) } }
    /// Ask an AI service (with the user's own key) to judge reasons, instead of the built-in judge.
    @Published var useAI: Bool { didSet { defaults.set(useAI, forKey: Self.useAIKey) } }
    /// Judge with Llama on this Mac through Ollama (no key, nothing leaves the Mac).
    @Published var useOllama: Bool { didSet { defaults.set(useOllama, forKey: Self.useOllamaKey) } }
    @Published var ollamaModel: String { didSet { defaults.set(ollamaModel, forKey: Self.ollamaModelKey) } }
    /// OpenAI-style endpoint and model; Groq's free tier by default.
    @Published var apiBase: String { didSet { defaults.set(apiBase, forKey: Self.apiBaseKey) } }
    @Published var apiModel: String { didSet { defaults.set(apiModel, forKey: Self.apiModelKey) } }
    @Published private(set) var unlockedUntil: [String: Date] = [:]
    @Published private(set) var waitingUntil: [String: Date] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        domains = defaults.stringArray(forKey: Self.domainsKey) ?? []
        waitSeconds = max(5, defaults.object(forKey: Self.waitKey) as? Int ?? 120)
        unlockMinutes = max(1, defaults.object(forKey: Self.unlockKey) as? Int ?? 15)
        useAI = defaults.object(forKey: Self.useAIKey) as? Bool ?? false
        useOllama = defaults.object(forKey: Self.useOllamaKey) as? Bool ?? false
        ollamaModel = defaults.string(forKey: Self.ollamaModelKey) ?? OllamaJudge.defaultModel
        apiBase = defaults.string(forKey: Self.apiBaseKey) ?? ChatJudge.defaultBase
        apiModel = defaults.string(forKey: Self.apiModelKey) ?? ChatJudge.defaultModel
    }

    /// The judge to ask: Llama on this Mac, else the cloud service with the saved key, else the built-in one.
    func judge(key: String?) -> ReasonJudging {
        if useOllama { return OllamaJudge(model: ollamaModel) }
        if useAI, let key { return ChatJudge(apiKey: key, baseURL: apiBase, model: apiModel) }
        return LocalJudge()
    }

    /// The model for text tasks such as Smart Tidy: Llama on this Mac, else the cloud service with the
    /// saved key; nil when neither is set up (the built-in judge can't do this).
    func assistant(key: String?) -> TextAssistant? {
        if useOllama { return TextAssistant(backend: .ollama(model: ollamaModel)) }
        if useAI, let key { return TextAssistant(backend: .chat(key: key, baseURL: apiBase, model: apiModel)) }
        return nil
    }

    /// The gated domain that covers `host` (a site covers its subdomains).
    func gatedDomain(for host: String) -> String? {
        domains.first { SiteRules.matches(host: host, domain: $0) }
    }

    /// True while `host` is gated and has not been opened up. Pure: safe to call while drawing.
    func isLocked(host: String, now: Date = Date()) -> Bool {
        guard enabled, let domain = gatedDomain(for: host) else { return false }
        if let until = unlockedUntil[domain], until > now { return false }
        return true
    }

    func unlock(host: String, now: Date = Date()) {
        guard let domain = gatedDomain(for: host) else { return }
        unlockedUntil[domain] = now.addingTimeInterval(TimeInterval(unlockMinutes) * 60)
        waitingUntil[domain] = nil
    }

    func lockAgain(host: String) {
        guard let domain = gatedDomain(for: host) else { return }
        unlockedUntil[domain] = nil
    }

    /// Starts the wait for `host`. Leaving the page and coming back does not restart it.
    func startWait(host: String, now: Date = Date()) {
        guard let domain = gatedDomain(for: host), waitingUntil[domain] == nil else { return }
        waitingUntil[domain] = now.addingTimeInterval(TimeInterval(waitSeconds))
    }

    /// Seconds left of a started wait (0 once it is over); nil if it hasn't been started.
    func waitRemaining(host: String, now: Date = Date()) -> TimeInterval? {
        guard let domain = gatedDomain(for: host), let until = waitingUntil[domain] else { return nil }
        return max(0, until.timeIntervalSince(now))
    }

    @discardableResult
    func addDomain(_ input: String) -> Bool {
        guard let domain = SiteRules.normalize(input), !domains.contains(domain) else { return false }
        domains.append(domain)
        domains.sort()
        defaults.set(domains, forKey: Self.domainsKey)
        return true
    }

    func removeDomain(_ domain: String) {
        domains.removeAll { $0 == domain }
        unlockedUntil[domain] = nil
        waitingUntil[domain] = nil
        defaults.set(domains, forKey: Self.domainsKey)
    }
}

/// What counts as "finishing something": a priority or task you wrote at least ten minutes ago, so
/// adding one and ticking it straight away doesn't open the gate.
enum GateRules {
    nonisolated static let minimumAge: TimeInterval = 10 * 60

    nonisolated static func eligible(_ item: CaptureItem, now: Date = Date()) -> Bool {
        !item.isDone && (item.kind == .priority || item.kind == .task) && now.timeIntervalSince(item.createdAt) >= minimumAge
    }

    /// Seconds until a too-fresh item may be used.
    nonisolated static func secondsUntilEligible(_ item: CaptureItem, now: Date = Date()) -> TimeInterval {
        max(0, minimumAge - now.timeIntervalSince(item.createdAt))
    }
}

/// The user's own API key for the judge, kept in the macOS Keychain.
enum GateKey {
    nonisolated static let service = "local.arcx.gate.judge"
    nonisolated private static let account = "api-key"

    nonisolated static func load() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account, kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    @discardableResult
    nonisolated static func save(_ key: String) -> Bool {
        delete()
        let attributes: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                         kSecAttrAccount as String: account, kSecValueData as String: Data(key.utf8)]
        return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
    }

    nonisolated static func delete() {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
    }
}
