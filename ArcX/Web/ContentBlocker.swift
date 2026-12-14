import Foundation
import WebKit

/// Compiled WKContentRuleList (native WebKit content blocking — no JavaScript involved).
@MainActor
final class ContentBlocker: ObservableObject {
    nonisolated static let enabledKey = "contentBlockerEnabled"
    nonisolated static let allowedKey = "contentBlockerAllowedSites"

    @Published private(set) var ruleList: WKContentRuleList?
    @Published private(set) var status = "Loading…"
    /// Sites where the user turned blocking off (a site covers its subdomains), sorted.
    @Published private(set) var allowedSites: [String] =
        (UserDefaults.standard.stringArray(forKey: ContentBlocker.allowedKey) ?? []).sorted()

    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    /// True when ads are allowed on `host` (it, or a domain it belongs to, is on the allow list).
    func isAllowed(_ host: String) -> Bool {
        allowedSites.contains { SiteRules.matches(host: host, domain: $0) }
    }

    /// The compiled list's name. It changes with the allow list, so each set of exceptions is its
    /// own compiled list. FNV-1a, because Swift's `hashValue` changes between launches.
    nonisolated static func identifier(allowing sites: [String]) -> String {
        guard !sites.isEmpty else { return "arcx-blocklist-v2" }
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in sites.sorted().joined(separator: ",").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100000001b3
        }
        return "arcx-blocklist-v2-" + String(hash, radix: 16)
    }

    /// Adds or removes a site from the allow list and recompiles. Returns the list that was in use,
    /// so the caller can take it off open tabs.
    func setAllowed(_ host: String, _ allowed: Bool) async -> WKContentRuleList? {
        let old = ruleList
        let oldID = Self.identifier(allowing: allowedSites)
        var sites = allowedSites.filter { !SiteRules.matches(host: host, domain: $0) }
        if allowed { sites.append(host) }
        allowedSites = sites.sorted()
        UserDefaults.standard.set(allowedSites, forKey: Self.allowedKey)
        await load()
        if oldID != Self.identifier(allowing: allowedSites) {
            let store: WKContentRuleListStore? = WKContentRuleListStore.default()
            store?.removeContentRuleList(forIdentifier: oldID) { _ in }
        }
        return old
    }

    /// Common ad / tracking hosts, blocked when loaded as third-party resources.
    nonisolated static let blockedDomains: [String] = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com",
        "googletagmanager.com", "googletagservices.com", "adservice.google.com", "pagead2.googlesyndication.com",
        "adnxs.com", "adsrvr.org", "advertising.com", "amazon-adsystem.com", "criteo.com", "criteo.net",
        "outbrain.com", "taboola.com", "scorecardresearch.com", "quantserve.com", "quantcount.com",
        "moatads.com", "pubmatic.com", "rubiconproject.com", "openx.net", "casalemedia.com", "bidswitch.net",
        "smartadserver.com", "yieldmo.com", "adform.net", "media.net", "hotjar.com", "mouseflow.com",
        "crazyegg.com", "fullstory.com", "chartbeat.com", "chartbeat.net", "mixpanel.com", "segment.io",
        "ads-twitter.com", "static.ads-twitter.com", "analytics.twitter.com", "bat.bing.com", "clarity.ms",
        "adroll.com", "zedo.com", "teads.tv", "33across.com", "sharethrough.com", "indexww.com", "lijit.com",
        "sovrn.com", "contextweb.com", "serving-sys.com", "doubleverify.com", "adsafeprotected.com",
        "imrworldwide.com", "krxd.net", "bluekai.com", "demdex.net", "everesttech.net", "rlcdn.com",
        "tapad.com", "agkn.com", "mathtag.com", "turn.com", "exelator.com", "spotxchange.com",
        "yieldlab.net", "adition.com", "smaato.net", "inmobi.com", "mgid.com", "revcontent.com",
        "propellerads.com", "popads.net", "adcolony.com", "unityads.unity3d.com", "app-measurement.com"
    ]

    nonisolated static func rulesJSON(allowing sites: [String] = []) -> String {
        var rules: [[String: Any]] = blockedDomains.map { domain in
            [
                "trigger": [
                    "url-filter": "^[a-z]+://([^/:]+\\.)?" + NSRegularExpression.escapedPattern(for: domain) + "[:/]",
                    "load-type": ["third-party"]
                ],
                "action": ["type": "block"]
            ]
        }
        rules.append([
            "trigger": ["url-filter": ".*"],
            "action": [
                "type": "css-display-none",
                "selector": "ins.adsbygoogle, .adsbygoogle, [id^='google_ads_iframe'], [id^='div-gpt-ad'], .ad-slot, .advertisement"
            ]
        ])
        if !sites.isEmpty {
            // Must come last: it cancels every rule above on pages of the allowed sites.
            rules.append([
                "trigger": ["url-filter": ".*", "if-domain": sites.map { "*" + $0 }],
                "action": ["type": "ignore-previous-rules"]
            ])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules),
              let json = String(data: data, encoding: .utf8) else { return "[]" }
        return json
    }

    func load() async {
        let defaultStore: WKContentRuleListStore? = WKContentRuleListStore.default()
        guard let store = defaultStore else {
            status = "Content blocking unavailable"
            return
        }
        if let existing = await lookUp(in: store) {
            ruleList = existing
            status = statusText
            return
        }
        let (list, errorMessage) = await compile(in: store)
        if let list {
            ruleList = list
            status = statusText
            store.removeContentRuleList(forIdentifier: "arcx-basic-blocklist-v1") { _ in }   // the list before exceptions
        } else {
            status = "Rule list failed to compile: \(errorMessage ?? "unknown error")"
        }
    }

    private var statusText: String {
        let base = "\(Self.blockedDomains.count) tracker/ad domains blocked"
        return allowedSites.isEmpty ? base : base + " · allowed on \(allowedSites.count) site\(allowedSites.count == 1 ? "" : "s")"
    }

    private func lookUp(in store: WKContentRuleListStore) async -> WKContentRuleList? {
        let identifier = Self.identifier(allowing: allowedSites)
        return await withCheckedContinuation { continuation in
            store.lookUpContentRuleList(forIdentifier: identifier) { list, _ in
                continuation.resume(returning: list)
            }
        }
    }

    private func compile(in store: WKContentRuleListStore) async -> (WKContentRuleList?, String?) {
        let json = Self.rulesJSON(allowing: allowedSites)
        let identifier = Self.identifier(allowing: allowedSites)
        return await withCheckedContinuation { continuation in
            store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) { list, error in
                continuation.resume(returning: (list, error?.localizedDescription))
            }
        }
    }
}
