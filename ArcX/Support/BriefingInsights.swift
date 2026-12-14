import Foundation

/// Small, honest calculations behind the briefing's suggestions. All of them read data that is
/// already on this Mac and say nothing when there is nothing to say.
@MainActor
enum BriefingInsights {
    struct UsualSite: Equatable {
        let host: String
        let visits: Int
        let home: URL
    }

    /// The sites visited most in the last `days` days (at least twice), skipping `excluding`
    /// (the ones already open). History is read once, newest entries first.
    static func usualSites(history: [HistoryEntry], now: Date, days: Int = 30, excluding: Set<String> = [],
                           limit: Int = 4) -> [UsualSite] {
        let since = now.addingTimeInterval(-TimeInterval(days) * 86_400)
        var counts: [String: Int] = [:]
        var schemes: [String: String] = [:]
        for entry in history where entry.date >= since {
            guard let host = entry.url.siteHost, let scheme = entry.url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else { continue }
            counts[host, default: 0] += 1
            if schemes[host] == nil { schemes[host] = scheme }
        }
        return counts
            .filter { $0.value >= 2 && !excluding.contains($0.key) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(limit)
            .compactMap { host, visits in
                URL(string: "\(schemes[host] ?? "https")://\(host)/").map { UsualSite(host: host, visits: visits, home: $0) }
            }
    }

    /// Open tabs nobody has touched for `olderThan`: not pinned, not the current tab, not the
    /// split partner. Only ever offered to the user, never closed on its own.
    static func staleTabs(in spaces: [Space], profileID: UUID?, now: Date, olderThan: TimeInterval = 7 * 86_400,
                          protecting protected: Set<UUID> = []) -> [BrowserTab] {
        var result: [BrowserTab] = []
        for space in spaces where profileID == nil || space.profileID == profileID {
            for tab in space.tabs where !tab.isPinned && tab.url != nil && !protected.contains(tab.id)
                && space.selectedTabID != tab.id && now.timeIntervalSince(tab.lastActive) > olderThan {
                result.append(tab)
            }
        }
        return result
    }

    /// The saved page that has waited longest.
    static func readNext(_ queue: [ReadingItem]) -> ReadingItem? {
        queue.filter { !$0.isCompleted }.min { $0.savedAt < $1.savedAt }
    }

    /// "From yesterday" / "From 3 days ago" for something written before today; nil for today.
    static func carryOver(since created: Date, now: Date, calendar: Calendar = .current) -> String? {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: created), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case ...0: return nil
        case 1: return "From yesterday"
        default: return "From \(days) days ago"
        }
    }
}
