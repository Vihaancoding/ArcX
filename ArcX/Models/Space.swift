import SwiftUI

/// A Space: a name, color, icon and its own tabs, pinned tabs and favorites. Its website data
/// comes from its profile.
@MainActor
final class Space: ObservableObject, Identifiable {
    nonisolated static let palette = ["#7C5CFF", "#FF5C8A", "#FF8A3D", "#F5C542", "#3DD68C", "#2EB8E6", "#5C7CFF", "#8E8E93"]

    /// Distinct default icons, handed out in order so no two spaces look alike in the space bar.
    nonisolated static let icons = [
        "sparkles", "leaf.fill", "flame.fill", "bolt.fill", "moon.stars.fill", "paintpalette.fill",
        "cup.and.saucer.fill", "mountain.2.fill", "atom", "tortoise.fill", "hare.fill", "drop.fill"
    ]

    /// Older placeholder icons that read as generic; they are swapped for a distinct one.
    nonisolated static let genericIcons: Set<String> = ["person.fill", "graduationcap.fill", "circle.fill"]

    let id: UUID

    @Published var name: String
    @Published var colorHex: String
    @Published var icon: String
    @Published var profileID: UUID
    @Published var pinnedTabs: [BrowserTab]
    @Published var tabs: [BrowserTab]
    @Published var selectedTabID: UUID?
    /// The grid at the top of the sidebar. Every space has its own favorites, like its pinned tabs.
    @Published var favorites: [Bookmark]
    /// Live tabs opened from this space's favorites, keyed by favorite id. They are not in
    /// `allTabs` (they have no row) and are not saved: a favorite reopens from its URL.
    @Published var favoriteTabs: [UUID: BrowserTab] = [:]

    init(id: UUID = UUID(), name: String, colorHex: String, icon: String, profileID: UUID,
         pinnedTabs: [BrowserTab] = [], tabs: [BrowserTab] = [], selectedTabID: UUID? = nil,
         favorites: [Bookmark] = []) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.icon = icon
        self.profileID = profileID
        self.pinnedTabs = pinnedTabs
        self.tabs = tabs
        self.selectedTabID = selectedTabID
        self.favorites = favorites
    }

    /// Expects a normalized record (see `SessionRecord.normalized()`), whose `profileID` is set.
    convenience init(record: SpaceRecord) {
        self.init(
            id: record.id,
            name: record.name,
            colorHex: record.colorHex,
            icon: record.icon,
            profileID: record.profileID ?? record.dataStoreID ?? UUID(),
            pinnedTabs: record.pinned.map { BrowserTab(record: $0, pinned: true) },
            tabs: record.tabs.map { BrowserTab(record: $0, pinned: false) },
            selectedTabID: record.selectedTabID,
            favorites: record.favorites ?? []
        )
    }

    var record: SpaceRecord {
        SpaceRecord(
            id: id,
            name: name,
            colorHex: colorHex,
            icon: icon,
            profileID: profileID,
            pinned: pinnedTabs.map { $0.record },
            tabs: tabs.map { $0.record },
            selectedTabID: selectedTabID,
            favorites: favorites
        )
    }

    var allTabs: [BrowserTab] { pinnedTabs + tabs }

    var selectedTab: BrowserTab? {
        guard let selectedTabID else { return nil }
        return allTabs.first { $0.id == selectedTabID }
            ?? favoriteTabs.values.first { $0.id == selectedTabID }
    }

    func containsFavoriteTab(_ tab: BrowserTab) -> Bool {
        favoriteTabs.values.contains { $0 === tab }
    }

    var color: Color { Color(hex: colorHex) ?? .accentColor }

    /// Folder names of pinned tabs, in first-appearance order.
    var pinnedFolders: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tab in pinnedTabs {
            if let folder = tab.folder, seen.insert(folder).inserted {
                result.append(folder)
            }
        }
        return result
    }
}
