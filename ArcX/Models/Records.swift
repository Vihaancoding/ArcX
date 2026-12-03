import Foundation

/// Codable snapshot of a tab, used for persistence and for "reopen closed tab".
struct TabRecord: Codable, Identifiable, Sendable {
    var id: UUID
    var url: URL?
    var title: String
    var faviconURL: URL?
    var folder: String?
    var scrollY: Double?
    var zoom: Double?
    /// Opaque WebKit session state (back/forward list, scroll, form state).
    var interactionState: Data?
    var lastActive: Date?
    /// User-chosen icon (an emoji or an SF Symbol name) shown instead of the favicon.
    var customIcon: String?
    /// "#RRGGBB" tint for an SF Symbol custom icon.
    var customIconColor: String?
    /// Where a pinned tab returns to when it is reset (nil for Today tabs).
    var pinnedURL: URL?
    /// Name the user gave the tab; shown instead of the page title.
    var customTitle: String?
}

struct ProfileRecord: Codable, Identifiable, Hashable, Sendable {
    /// Also the identifier of the profile's persistent `WKWebsiteDataStore`.
    var id: UUID
    var name: String
    var arcProfile: String?
}

struct SpaceRecord: Codable, Identifiable, Sendable {
    var id: UUID
    var name: String
    var colorHex: String
    var icon: String
    var profileID: UUID?
    /// Version 1 sessions: each space had its own data store. Migrated to a profile on load.
    var dataStoreID: UUID?
    var arcProfile: String?
    var pinned: [TabRecord]
    var tabs: [TabRecord]
    var selectedTabID: UUID?
    /// The space's own favorites. Missing before version 3, when favorites were one global list.
    var favorites: [Bookmark]?
}

struct SessionRecord: Codable, Sendable {
    static let currentVersion = 3

    var version: Int
    /// Missing in version 1 sessions.
    var profiles: [ProfileRecord]?
    var spaces: [SpaceRecord]
    var selectedSpaceID: UUID?
    /// Versions 1 and 2 only: one favorites list for every space. Version 3 keeps favorites on
    /// each space, and `normalized()` moves this list into a single space.
    var favorites: [Bookmark]?
    var sidebarVisible: Bool

    /// Makes the session self-consistent: at least one profile and one space exist, and every
    /// space points at an existing profile. A version 1 space becomes a profile of its own,
    /// named after the space and reusing its data store, so its logins carry over. The global
    /// favorites of a version 1 or 2 session go to the space that was selected (not to every
    /// space), so nothing is duplicated.
    func normalized() -> SessionRecord {
        var result = self
        var profiles = self.profiles ?? []
        var known = Set(profiles.map(\.id))
        for index in result.spaces.indices {
            var space = result.spaces[index]
            if let id = space.profileID, known.contains(id) {
                // Already consistent.
            } else if let legacy = space.dataStoreID, space.profileID == nil {
                if known.insert(legacy).inserted {
                    profiles.append(ProfileRecord(id: legacy, name: space.name, arcProfile: space.arcProfile))
                }
                space.profileID = legacy
            } else {
                space.profileID = nil
            }
            space.dataStoreID = nil
            space.arcProfile = nil
            result.spaces[index] = space
        }
        if profiles.isEmpty {
            profiles = [ProfileRecord(id: UUID(), name: "Default")]
        }
        for index in result.spaces.indices where result.spaces[index].profileID == nil {
            result.spaces[index].profileID = profiles[0].id
        }
        if result.spaces.isEmpty {
            result.spaces = [SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: Space.icons[0],
                                         profileID: profiles[0].id, pinned: [], tabs: [])]
        }
        if !result.spaces.contains(where: { $0.id == result.selectedSpaceID }) {
            result.selectedSpaceID = result.spaces.first?.id
        }
        if let legacy = result.favorites, !legacy.isEmpty,
           let index = result.spaces.firstIndex(where: { $0.id == result.selectedSpaceID }) {
            var owned = result.spaces[index].favorites ?? []
            for favorite in legacy where !owned.contains(where: { $0.url == favorite.url }) {
                owned.append(favorite)
            }
            result.spaces[index].favorites = owned
        }
        result.favorites = nil
        result.profiles = profiles
        result.version = Self.currentVersion
        return result
    }
}

struct Bookmark: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var url: URL
    var folder: String?
    var customIcon: String?
    var customIconColor: String?
}

struct HistoryEntry: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var url: URL
    var title: String
    var date: Date
    /// Profile the page was visited in. nil (entries from before profiles) = the first profile.
    var profileID: UUID?
}

/// Why a tab left the sidebar. Shown in the Archive so a closed tab is never a mystery.
enum ClosedReason: String, Codable, Sendable {
    case closed, archived, tidied, cleared, inactive

    var label: String {
        switch self {
        case .closed: return "Closed"
        case .archived: return "Archived"
        case .tidied: return "Tidied"
        case .cleared: return "Cleared"
        case .inactive: return "Unused for a while"
        }
    }
}

/// A tab that left the sidebar: closed by hand, archived, tidied, cleared or unused for a while.
/// This is the one persistent closed-tab list (History is a separate list of visits).
struct ArchivedTab: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var url: URL
    var faviconURL: URL?
    var spaceName: String
    var archivedAt: Date
    var customIcon: String?
    var customIconColor: String?
    var customTitle: String?
    // Added later; optional so archives saved by older versions still decode.
    var tabID: UUID? = nil
    var spaceID: UUID? = nil
    var reason: ClosedReason? = nil
    var wasPinned: Bool? = nil
}
