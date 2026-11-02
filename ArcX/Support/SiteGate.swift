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
    nonisolated static let schoolDaysKey = "gateSchoolDays"
    nonisolated static let schoolStartKey = "gateSchoolStart"
    nonisolated static let schoolEndKey = "gateSchoolEnd"
    nonisolated static let openDuringSchoolKey = "gateOpenDuringSchool"
    nonisolated static let apiBaseKey = "gateAPIBase"
    nonisolated static let apiModelKey = "gateAPIModel"

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.enabledKey) } }
    @Published private(set) var domains: [String]
    @Published var waitSeconds: Int { didSet { defaults.set(waitSeconds, forKey: Self.waitKey) } }
    @Published var unlockMinutes: Int { didSet { defaults.set(unlockMinutes, forKey: Self.unlockKey) } }
    /// Ask an AI service (with the user's own key) to judge reasons, instead of the built-in judge.
    @Published var useAI: Bool { didSet { defaults.set(useAI, forKey: Self.useAIKey) } }
    /// School hours: the days (1 = Sunday … 7 = Saturday) and the times of day (minutes after midnight)
    /// when sites marked "open during school hours" are not gated.
    @Published var schoolDays: Set<Int> { didSet { defaults.set(Array(schoolDays).sorted(), forKey: Self.schoolDaysKey) } }
    @Published var schoolStart: Int { didSet { defaults.set(schoolStart, forKey: Self.schoolStartKey) } }
    @Published var schoolEnd: Int { didSet { defaults.set(schoolEnd, forKey: Self.schoolEndKey) } }
    @Published private(set) var openDuringSchool: [String]
    var calendar: Calendar = .current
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
        schoolDays = Set((defaults.array(forKey: Self.schoolDaysKey) as? [Int]) ?? [2, 3, 4, 5, 6])
        schoolStart = defaults.object(forKey: Self.schoolStartKey) as? Int ?? 8 * 60 + 30
        schoolEnd = defaults.object(forKey: Self.schoolEndKey) as? Int ?? 15 * 60 + 30
        openDuringSchool = defaults.stringArray(forKey: Self.openDuringSchoolKey) ?? []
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
        if openDuringSchool.contains(domain), isSchoolTime(now) { return false }
        return true
    }

    /// Inside the school days and hours. An end at or before the start means "no hours".
    func isSchoolTime(_ now: Date = Date()) -> Bool {
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: now)
        guard let weekday = parts.weekday, schoolDays.contains(weekday), schoolEnd > schoolStart else { return false }
        let minute = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        return minute >= schoolStart && minute < schoolEnd
    }

    func setOpenDuringSchool(_ domain: String, _ open: Bool) {
        guard domains.contains(domain) else { return }
        openDuringSchool.removeAll { $0 == domain }
        if open { openDuringSchool.append(domain) }
        defaults.set(openDuringSchool, forKey: Self.openDuringSchoolKey)
    }

    /// Opens `host` for `minutes` (as the judge decided), never longer than the "Stays open" setting.
    @discardableResult
    func unlock(host: String, minutes: Int? = nil, now: Date = Date()) -> Int {
        guard let domain = gatedDomain(for: host) else { return 0 }
        let granted = min(max(1, minutes ?? unlockMinutes), unlockMinutes)
        unlockedUntil[domain] = now.addingTimeInterval(TimeInterval(granted) * 60)
        waitingUntil[domain] = nil
        return granted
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
        openDuringSchool.removeAll { $0 == domain }
        defaults.set(openDuringSchool, forKey: Self.openDuringSchoolKey)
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
