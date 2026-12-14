import Foundation

/// A group of open tabs showing the same page. `keep` stays; `extras` are what the user may close.
struct DuplicateGroup: Identifiable {
    let key: String
    let keep: BrowserTab
    let extras: [BrowserTab]
    var id: String { key }
}

struct TabHit: Identifiable {
    let tab: BrowserTab
    let space: Space
    var id: UUID { tab.id }
}

/// Pure functions over the open tabs: search across Spaces and duplicate detection. Both stay
/// inside one profile, so a Work tab never shows up (or counts as a duplicate) next to a Personal one.
@MainActor
enum TabTools {
    /// Tabs of `profileID` whose title or address contains every word of `query`. An empty query
    /// lists the most recently active tabs, leaving private tabs out (a typed query finds them, and
    /// callers label them "Private"). Cheap enough for thousands of tabs: one pass, no sorting
    /// of the whole set for a typed query beyond the matches.
    static func search(_ query: String, in spaces: [Space], profileID: UUID?, limit: Int = 50) -> [TabHit] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var hits: [TabHit] = []
        for space in spaces where profileID == nil || space.profileID == profileID {
            for tab in space.allTabs {
                if words.isEmpty {
                    if tab.isPrivate { continue }
                    hits.append(TabHit(tab: tab, space: space))
                    continue
                }
                let title = tab.displayTitle.lowercased()
                let address = tab.url?.absoluteString.lowercased() ?? ""
                if words.allSatisfy({ title.contains($0) || address.contains($0) }) {
                    hits.append(TabHit(tab: tab, space: space))
                }
            }
        }
        hits.sort { $0.tab.lastActive > $1.tab.lastActive }
        return Array(hits.prefix(limit))
    }

    /// Open tabs of one profile that show the same page. Which one stays: the selected tab, else a
    /// pinned one, else the most recently used. Pinned tabs are never offered for closing, and
    /// the tab in the split view's second pane is left alone too.
    static func duplicateGroups(in spaces: [Space], profileID: UUID?, selected: BrowserTab?,
                                protecting protected: Set<UUID> = []) -> [DuplicateGroup] {
        var byKey: [String: [BrowserTab]] = [:]
        var order: [String] = []
        for space in spaces where profileID == nil || space.profileID == profileID {
            for tab in space.allTabs where !tab.isPrivate {
                guard let key = PageIdentity.key(tab.url) else { continue }
                if byKey[key] == nil { order.append(key) }
                byKey[key, default: []].append(tab)
            }
        }
        var groups: [DuplicateGroup] = []
        for key in order {
            guard let tabs = byKey[key], tabs.count > 1 else { continue }
            let keep = tabs.first { $0 === selected }
                ?? tabs.first { $0.isPinned }
                ?? tabs.max { $0.lastActive < $1.lastActive }!
            let extras = tabs.filter { $0 !== keep && !$0.isPinned && !protected.contains($0.id) }
            if !extras.isEmpty { groups.append(DuplicateGroup(key: key, keep: keep, extras: extras)) }
        }
        return groups
    }
}
