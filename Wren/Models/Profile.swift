import SwiftUI
import WebKit

/// A profile: a name and its own persistent, isolated website data (cookies, localStorage,
/// IndexedDB, cache) plus its own browsing history. Every Space uses exactly one profile,
/// and several spaces can share one. There is no separate profile switcher: the current
/// space decides the active profile.
@MainActor
final class Profile: ObservableObject, Identifiable {
    /// Also the identifier of the profile's `WKWebsiteDataStore`.
    let id: UUID

    @Published var name: String

    /// Arc profile directory this profile's data came from ("Default", "Profile 1", …), if imported.
    var arcProfile: String?

    private var cachedDataStore: WKWebsiteDataStore?

    init(id: UUID = UUID(), name: String, arcProfile: String? = nil) {
        self.id = id
        self.name = name
        self.arcProfile = arcProfile
    }

    convenience init(record: ProfileRecord) {
        self.init(id: record.id, name: record.name, arcProfile: record.arcProfile)
    }

    var record: ProfileRecord {
        ProfileRecord(id: id, name: name, arcProfile: arcProfile)
    }

    /// Persistent, isolated cookies/storage for this profile (macOS 14+ API).
    var dataStore: WKWebsiteDataStore {
        if let cachedDataStore { return cachedDataStore }
        let store = WKWebsiteDataStore(forIdentifier: id)
        store.proxyConfigurations = ProxySettings.load(BrowserState.preferences).configurations()
        cachedDataStore = store
        return store
    }

    func releaseDataStore() {
        cachedDataStore = nil
    }
}
