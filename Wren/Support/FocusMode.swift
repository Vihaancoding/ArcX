import Foundation

/// Which site a block or limit applies to: the host without "www.".
enum SiteRules {
    /// "https://www.Reddit.com/r/x" or "reddit.com" → "reddit.com". Nil for text that isn't a host.
    nonisolated static func normalize(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let range = text.range(of: "://") { text = String(text[range.upperBound...]) }
        if let slash = text.firstIndex(where: { "/?#".contains($0) }) { text = String(text[..<slash]) }
        if let colon = text.firstIndex(of: ":") { text = String(text[..<colon]) }
        if text.hasPrefix("www.") { text = String(text.dropFirst(4)) }
        guard text.contains("."), !text.hasPrefix("."), !text.hasSuffix("."),
              text.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return text
    }

    /// `host` is `domain` or one of its subdomains ("old.reddit.com" matches "reddit.com").
    nonisolated static func matches(host: String, domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
}

/// Focus Mode: while it is on, the sites you listed are replaced by a calm interruption page inside
/// Wren. It only affects Wren (it does not turn on macOS Focus or touch other apps), it applies to
/// every Space and Profile, and it has no timer of its own: the end time is a date, so it survives a
/// restart and simply expires when that date passes.
@MainActor
final class FocusMode: ObservableObject {
    nonisolated static let activeKey = "focusActive"
    nonisolated static let endsAtKey = "focusEndsAt"
    nonisolated static let startedAtKey = "focusStartedAt"
    nonisolated static let domainsKey = "focusBlockedDomains"
    nonisolated static let blocksSitesKey = "focusBlocksSites"
    nonisolated static let silencesKey = "focusSilencesNotifications"

    @Published private(set) var isOn: Bool
    @Published private(set) var endsAt: Date?
    /// When the session began, so a timed session can show how far along it is.
    @Published private(set) var startedAt: Date?
    @Published private(set) var blockedDomains: [String]
    @Published var blocksSites: Bool { didSet { defaults.set(blocksSites, forKey: Self.blocksSitesKey) } }
    /// Website notifications are held back (not shown) while Focus is on.
    @Published var silencesNotifications: Bool { didSet { defaults.set(silencesNotifications, forKey: Self.silencesKey) } }

    /// "Allow for 10 minutes" overrides. Deliberately not saved: a restart ends them.
    private var allowedUntil: [String: Date] = [:]
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        isOn = defaults.bool(forKey: Self.activeKey)
        endsAt = defaults.object(forKey: Self.endsAtKey) as? Date
        startedAt = defaults.object(forKey: Self.startedAtKey) as? Date
        blockedDomains = defaults.stringArray(forKey: Self.domainsKey) ?? []
        blocksSites = defaults.object(forKey: Self.blocksSitesKey) as? Bool ?? true
        silencesNotifications = defaults.object(forKey: Self.silencesKey) as? Bool ?? true
        expireIfNeeded()
    }

    /// On right now: started, and not past its end time. Pure, so views can call it while drawing.
    func isActive(at now: Date = Date()) -> Bool {
        guard isOn else { return false }
        if let endsAt { return endsAt > now }
        return true
    }

    func remaining(at now: Date = Date()) -> TimeInterval? {
        guard isActive(at: now), let endsAt else { return nil }
        return endsAt.timeIntervalSince(now)
    }

    /// 0…1 through a timed session; nil for an open-ended one or when Focus is off.
    func progress(at now: Date = Date()) -> Double? {
        guard isActive(at: now), let startedAt, let endsAt, endsAt > startedAt else { return nil }
        return min(1, max(0, now.timeIntervalSince(startedAt) / endsAt.timeIntervalSince(startedAt)))
    }

    func start(minutes: Int?, now: Date = Date()) {
        isOn = true
        startedAt = now
        endsAt = minutes.map { now.addingTimeInterval(TimeInterval($0) * 60) }
        allowedUntil = [:]
        persist()
    }

    func end() {
        isOn = false
        endsAt = nil
        startedAt = nil
        allowedUntil = [:]
        persist()
    }

    /// Turns a finished session off. Called from places that may mutate state (never from a view body).
    @discardableResult
    func expireIfNeeded(now: Date = Date()) -> Bool {
        guard isOn, let endsAt, endsAt <= now else { return false }
        end()
        return true
    }

    func isBlocked(host: String, at now: Date = Date()) -> Bool {
        guard isActive(at: now), blocksSites else { return false }
        if let until = allowedUntil[host], until > now { return false }
        return blockedDomains.contains { SiteRules.matches(host: host, domain: $0) }
    }

    func allow(host: String, minutes: Int = 10, now: Date = Date()) {
        allowedUntil[host] = now.addingTimeInterval(TimeInterval(minutes) * 60)
        objectWillChange.send()
    }

    @discardableResult
    func addDomain(_ input: String) -> Bool {
        guard let domain = SiteRules.normalize(input), !blockedDomains.contains(domain) else { return false }
        blockedDomains.append(domain)
        blockedDomains.sort()
        persist()
        return true
    }

    func removeDomain(_ domain: String) {
        blockedDomains.removeAll { $0 == domain }
        persist()
    }

    private func persist() {
        defaults.set(isOn, forKey: Self.activeKey)
        defaults.set(endsAt, forKey: Self.endsAtKey)
        defaults.set(startedAt, forKey: Self.startedAtKey)
        defaults.set(blockedDomains, forKey: Self.domainsKey)
    }
}

/// Daily and per-site browsing limits, measured by the same Screen Time store as the reports, so
/// there is one clock and one total. Reaching a limit shows an interruption page; it never closes
/// anything, and "Continue" or turning limits off is always one click away.
@MainActor
final class UsageLimits: ObservableObject {
    nonisolated static let enabledKey = "limitsEnabled"
    nonisolated static let dailyKey = "limitsDailyMinutes"
    nonisolated static let sitesKey = "limitsSiteMinutes"
    nonisolated static let suspendedKey = "limitsSuspendedUntil"

    enum Scope: Equatable {
        case daily
        case site(String)
    }

    enum Verdict: Equatable {
        case ok
        /// Close to a limit: `remaining` seconds left of `scope`.
        case approaching(remaining: TimeInterval, scope: Scope)
        case reached(Scope)
    }

    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.enabledKey) } }
    @Published var dailyMinutes: Int { didSet { defaults.set(dailyMinutes, forKey: Self.dailyKey) } }
    @Published private(set) var siteMinutes: [String: Int]
    @Published private(set) var suspendedUntil: Date?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        dailyMinutes = defaults.integer(forKey: Self.dailyKey)
        siteMinutes = (defaults.dictionary(forKey: Self.sitesKey) as? [String: Int]) ?? [:]
        suspendedUntil = defaults.object(forKey: Self.suspendedKey) as? Date
    }

    var hasAnyLimit: Bool { dailyMinutes > 0 || !siteMinutes.isEmpty }

    func isSuspended(at now: Date = Date()) -> Bool {
        guard let suspendedUntil else { return false }
        return suspendedUntil > now
    }

    /// "Continue for 15 minutes": limits stay off until then, then apply again.
    func suspend(minutes: Int, now: Date = Date()) {
        suspendedUntil = now.addingTimeInterval(TimeInterval(minutes) * 60)
        defaults.set(suspendedUntil, forKey: Self.suspendedKey)
    }

    func resume() {
        suspendedUntil = nil
        defaults.removeObject(forKey: Self.suspendedKey)
    }

    func setSiteLimit(_ input: String, minutes: Int) {
        guard let domain = SiteRules.normalize(input), minutes > 0 else { return }
        siteMinutes[domain] = minutes
        defaults.set(siteMinutes, forKey: Self.sitesKey)
    }

    func removeSiteLimit(_ domain: String) {
        siteMinutes[domain] = nil
        defaults.set(siteMinutes, forKey: Self.sitesKey)
    }

    /// Warn when this little is left: 10 minutes, or a fifth of the limit if that is shorter.
    nonisolated static func warningWindow(forLimitMinutes minutes: Int) -> TimeInterval {
        min(600, TimeInterval(minutes) * 60 * 0.2)
    }

    /// The site limit that applies to `host`: the most specific matching domain, so with limits on
    /// both reddit.com and old.reddit.com, old.reddit.com uses its own. Ties go to the first in
    /// alphabetical order, so the answer never depends on dictionary order.
    nonisolated static func limitDomain(for host: String, in domains: [String]) -> String? {
        domains.filter { SiteRules.matches(host: host, domain: $0) }
            .min { $0.count != $1.count ? $0.count > $1.count : $0 < $1 }
    }

    /// Where `host` stands against the daily limit and its own site limit. A reached limit wins over
    /// a warning; the daily limit is checked first.
    func verdict(host: String?, store: ScreenTimeStore, now: Date = Date()) -> Verdict {
        guard enabled, !isSuspended(at: now) else { return .ok }
        var warning: Verdict = .ok
        func consider(limitMinutes: Int, used: TimeInterval, scope: Scope) -> Verdict? {
            guard limitMinutes > 0 else { return nil }
            let remaining = TimeInterval(limitMinutes) * 60 - used
            if remaining <= 0 { return .reached(scope) }
            if remaining <= Self.warningWindow(forLimitMinutes: limitMinutes) {
                if case .approaching(let current, _) = warning, current <= remaining { return nil }
                warning = .approaching(remaining: remaining, scope: scope)
            }
            return nil
        }
        if let hit = consider(limitMinutes: dailyMinutes, used: store.total(on: now), scope: .daily) { return hit }
        if let host, let domain = Self.limitDomain(for: host, in: Array(siteMinutes.keys)),
           let hit = consider(limitMinutes: siteMinutes[domain] ?? 0, used: store.seconds(on: now, matching: domain), scope: .site(domain)) {
            return hit
        }
        return warning
    }
}

/// Why a page is replaced by the interruption screen.
enum PageBlock: Equatable {
    case focus(host: String)
    case limit(UsageLimits.Scope)
}
