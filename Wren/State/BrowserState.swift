import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

enum CommandBarScope {
    case all
    case spaces
    /// Search the open tabs of every Space in this profile.
    case tabs
}

struct ClosedTab {
    let record: TabRecord
    let spaceID: UUID
    let index: Int
    var pinned = false
}

/// Central app state (MVVM view model). All tab/space mutations go through here.
@MainActor
final class BrowserState: ObservableObject {
    @Published private(set) var profiles: [Profile] = []
    @Published var spaces: [Space] = []
    @Published var selectedSpaceID: UUID?
    @Published private(set) var bookmarks: [Bookmark] = []
    /// Browsing history of every profile. Views read `history`, the current profile's part.
    @Published private var allHistory: [HistoryEntry] = []
    @Published var sidebarVisible = true
    /// Which Library button (sidebar or compact toolbar) is presenting the Library popover, if
    /// any. Kept in state, not in the view, so there is only ever one popover and the
    /// hover-revealed sidebar can stay open while it shows.
    @Published var libraryAnchor: LibraryAnchor?
    var libraryVisible: Bool { libraryAnchor != nil }
    /// Section the Library should open on (the sidebar's Archive button sets it); consumed on open.
    @Published var libraryRequest: LibrarySection?
    /// Which part of the History window is showing; commands set it before opening the window.
    @Published var historySection: HistorySection = .history

    @Published var commandBarVisible = false
    @Published private(set) var commandBarOpensNewTab = true
    @Published private(set) var commandBarInitialText = ""
    @Published private(set) var commandBarToken = UUID()
    @Published private(set) var commandBarScope: CommandBarScope = .all

    /// Direction the sidebar slides when switching spaces.
    @Published private(set) var spaceTransitionEdge: Edge = .trailing
    /// True when the last space change should animate in the sidebar (false after a swipe, which
    /// has already slid the pages into place).
    private(set) var animatesSpaceChange = false
    @Published private(set) var archivedTabs: [ArchivedTab] = []
    @Published var spaceSheet: SpaceSheet?

    @Published var findBarVisible = false
    @Published var findText = ""
    @Published var findNotFound = false
    @Published private(set) var findFocusToken = UUID()

    @Published var splitTabID: UUID?
    /// Tab whose "Change Icon…" picker is open.
    @Published var iconPickerTabID: UUID?
    /// Tab whose name is being edited (inline in the sidebar, or in a sheet without one).
    @Published var renamingTabID: UUID?
    @Published private(set) var closedTabs: [ClosedTab] = []
    /// The floating "125%  − + Reset" capsule shown after a zoom change.
    @Published private(set) var zoomHUDVisible = false
    private var zoomHUDHovered = false
    private var zoomHUDHideItem: DispatchWorkItem?

    /// The floating Peek over the current page, and the space whose website data it uses.
    @Published private(set) var peekTab: BrowserTab?
    private var peekSpaceID: UUID?

    /// The one ephemeral (`nonPersistent`) website data store every private tab shares. Created
    /// with the first private tab and dropped with the last, so its cookies, logins and storage
    /// go with it and the next private tab starts empty. Never a profile's persistent store.
    private(set) var privateDataStore: WKWebsiteDataStore?

    /// The sidebar tab or favorite being dragged right now, recorded when the drag starts so
    /// drops can resolve it without waiting on the pasteboard. Cleared on drop, once the mouse
    /// button is released (a cancelled drag), or on the next mouse-down / key-down.
    @Published private(set) var draggingTabID: UUID?
    @Published private(set) var draggingFavoriteID: UUID?
    private(set) var dragStartedAt: Date?
    private var dragEndMonitor: Any?
    /// Notices that the mouse button is up again after a drag that no drop target took.
    private var dragEndWatch: Task<Void, Never>?

    let downloads = DownloadManager()
    let contentBlocker = ContentBlocker()
    let sleepManager = TabSleepManager()
    let swipe = SpaceSwipeController()
    let fullScreenEscape = FullScreenEscape()
    let extensions = ExtensionManager()
    let passwords = PasswordManager()
    /// Focus and limits settings. UI tests use a throwaway suite so they never touch real preferences.
    nonisolated static let preferences: UserDefaults = {
        guard UITestSupport.isActive, let suite = UserDefaults(suiteName: "local.wren.uitest") else { return .standard }
        suite.removePersistentDomain(forName: "local.wren.uitest")
        return suite
    }()
    let focus = FocusMode(defaults: BrowserState.preferences)
    let limits = UsageLimits(defaults: BrowserState.preferences)
    /// Wren's saved per-site permission choices, keyed by profile and origin.
    let sitePermissions = SitePermissionStore(persists: !UITestSupport.isActive)
    @Published var showingSitePermissions = false
    /// The first-run tour is showing (see `BrowserState+Onboarding.swift`).
    @Published var onboardingVisible = false
    /// Sheets, popovers and alerts owned by the sidebar that are open right now. The hover-revealed
    /// sidebar (auto-hide) stays up while any is (see `BrowserState+SidebarHold.swift`).
    @Published var sidebarHolds: Set<String> = []
    /// Whether the tour has been seen, and how it ended. Tests replace it with a throwaway store.
    var onboardingProgress = OnboardingProgress(defaults: BrowserState.preferences)
    /// Update checks against GitHub Releases (see `BrowserState+Updates.swift`).
    let updates = UpdateController(defaults: BrowserState.preferences)
    /// The ArcX import window's choices (folders, what was read). Kept here so closing the window
    /// doesn't make you pick them again.
    let arcxImporter = ArcXImporter()
    /// The proxy for all browsing (Settings › Proxy).
    @Published private(set) var proxySettings = ProxySettings.load(BrowserState.preferences)
    /// True when this launch found none of Wren's saved files: a brand-new install, the only case
    /// that shows the tour on its own. False for updates and for states built from a given session.
    private(set) var isNewInstall = false

    // Morning Briefing, notes, capture and developer tools (see BrowserState+Workspace.swift).
    let briefing = BriefingSettings(defaults: BrowserState.preferences)
    private(set) lazy var workspace = WorkspaceStore(
        fileURL: persists ? Persistence.directory.appendingPathComponent("workspace.json") : nil)
    let feeds = FeedService()
    let agenda = DayAgenda()
    let diagnostics = NavigationDiagnostics()
    @Published var briefingVisible = false
    /// Summarise This Page (see `BrowserState+Summary.swift`). The key lives in the Keychain, except in UI tests.
    let summarizer = PageSummarizer(
        settings: SummarySettings(defaults: BrowserState.preferences),
        keyStore: UITestSupport.isActive ? InMemorySummaryKeyStore() : KeychainSummaryKeyStore())
    @Published var summaryPanelVisible = false
    @Published var devPanel: DevPanelTab?
    @Published var viewport: ViewportSize?
    @Published var noteDraft: NoteDraft?
    @Published var sessionNameDraft: String?
    /// A one-line confirmation shown for a moment ("Saved to Reading Queue").
    @Published var notice: String?
    var noticeTask: Task<Void, Never>?
    /// UI tests only: the PerfProbe summary, read through the accessibility tree.
    @Published private(set) var perfSummary = ""
    @Published private(set) var tidyFeedback: String?
    private var tidyFeedbackTask: Task<Void, Never>?
    private(set) lazy var permissions = PermissionCoordinator(state: self)
    private(set) lazy var permissionBridge = PermissionBridge(state: self)
    /// Browsing time, on this Mac only (see `ScreenTimeTracker` for what counts).
    let screenTime = ScreenTimeStore(persists: !UITestSupport.isActive)
    private(set) lazy var screenTimeTracker = ScreenTimeTracker(store: screenTime) { [weak self] in
        self?.screenTimeContext() ?? ScreenTimeTracker.Context()
    }

    private var saveWorkItem: DispatchWorkItem?
    private var historyDirty = false
    private var bookmarksDirty = false
    private var archiveDirty = false
    private var started = false
    /// False for states built from a given session (unit tests): nothing is written to disk.
    private let persists: Bool

    nonisolated static let pictureInPictureScript = """
    (() => {
      if (document.pictureInPictureElement) { return true; }
      for (const v of document.querySelectorAll('video')) {
        if (v.webkitPresentationMode === 'picture-in-picture') { return true; }
      }
      return false;
    })()
    """

    /// With `session`, starts from that session instead of the files on disk and never saves.
    init(session: SessionRecord? = nil) {
        persists = session == nil
        if let session {
            apply(session)
        } else {
            restore()
        }
        downloads.state = self
        updates.beforeRelaunch = { [weak self] in self?.saveNow(synchronously: true) }
        sleepManager.state = self
        swipe.state = self
        extensions.state = self
        passwords.state = self
    }

    // MARK: Derived state

    var currentSpace: Space? {
        spaces.first { $0.id == selectedSpaceID } ?? spaces.first
    }

    var selectedTab: BrowserTab? { currentSpace?.selectedTab }

    var splitTab: BrowserTab? {
        guard let splitTabID else { return nil }
        return currentSpace?.allTabs.first { $0.id == splitTabID }
    }

    /// Every tab. Favorites own none: clicking one navigates the current tab.
    var allTabs: [BrowserTab] { spaces.flatMap { $0.allTabs } }

    /// The current space's favorites. Favorites belong to a space; there is no global list.
    var favorites: [Bookmark] { currentSpace?.favorites ?? [] }

    /// The active profile is always the current space's profile.
    var currentProfile: Profile? { currentSpace.map { profile(for: $0) } }

    /// Profiles always has at least one entry; spaces always point at an existing profile.
    func profile(for space: Space) -> Profile {
        profiles.first { $0.id == space.profileID } ?? profiles[0]
    }

    func profile(withID id: UUID) -> Profile? {
        profiles.first { $0.id == id }
    }

    func spaces(using profile: Profile) -> [Space] {
        spaces.filter { $0.profileID == profile.id }
    }

    /// The current profile's history.
    var history: [HistoryEntry] {
        guard let current = currentProfile?.id else { return [] }
        return allHistory.filter { $0.profileID == current }
    }

    /// The tab (or Peek) that owns a web view.
    func tab(showing webView: WKWebView?) -> BrowserTab? {
        guard let webView else { return nil }
        if peekTab?.webView === webView { return peekTab }
        return allTabs.first { $0.webView === webView }
    }

    /// The space whose pinned or Today list holds the tab. Favorite tabs have no row; see `owner(of:)`.
    func space(containing tab: BrowserTab) -> Space? {
        spaces.first { space in space.allTabs.contains { $0 === tab } }
    }

    /// The space a tab belongs to, including a favorite's tab, which belongs to the favorite's space.
    func owner(of tab: BrowserTab) -> Space? {
        space(containing: tab)
    }

    /// The shared private store, created on first use.
    func privateStore() -> WKWebsiteDataStore {
        if let privateDataStore { return privateDataStore }
        let store = WKWebsiteDataStore.nonPersistent()
        store.proxyConfigurations = proxySettings.configurations()
        privateDataStore = store
        return store
    }

    /// The private store if one exists now; never creates it.
    var existingPrivateStore: WKWebsiteDataStore? { privateDataStore }

    /// Drops the private store once no private tab is left (and none is in a Peek).
    func releasePrivateStoreIfUnused() {
        guard privateTabs.isEmpty, peekTab?.isPrivate != true else { return }
        privateDataStore = nil
        forgetPrivateSummary()
        downloads.forgetPrivateDownloads()
    }

    /// A summary of a private page is not kept once the last private tab is gone.
    func forgetPrivateSummary() {
        guard summarizer.pageIsPrivate else { return }
        summarizer.reset()
        summaryPanelVisible = false
    }

    /// The profile whose storage the tab uses: its space's.
    func profile(containing tab: BrowserTab) -> Profile? {
        if let space = owner(of: tab) { return profile(for: space) }
        if tab === peekTab, let space = peekSpace { return profile(for: space) }
        return nil
    }


    /// A tab is visible when it's the selected tab of the current space or its split partner.
    func isVisible(_ tab: BrowserTab) -> Bool {
        guard let space = currentSpace else { return false }
        return space.selectedTab === tab || (splitTabID == tab.id && splitTab === tab)
    }

    // MARK: Lifecycle

    func start() {
        guard !started else { return }
        started = true
        archiveStaleTodayTabs()
        // Before the first web view exists, so every configuration gets the extension controller.
        extensions.start()
        if let tab = selectedTab { wake(tab) }
        sleepManager.start()
        screenTimeTracker.onGoalReached = { total in
            Task { @MainActor in ScreenTimeReminder.post(total: total) }
        }
        screenTimeTracker.start()
        launchBriefingIfDue()
        showOnboardingIfFirstRun()
        scheduleAutomaticUpdateCheck()
        swipe.start()
        if !UITestSupport.isActive { fullScreenEscape.start(state: self) }
        startDragEndMonitor()
        Task {
            await contentBlocker.load()
            applyContentBlocker()
        }
    }

    private func restore() {
        if UITestSupport.isActive {
            seedForUITests()
            return
        }
        // Checked before anything is loaded or saved, so the tour can tell a new install from an update.
        isNewInstall = !Persistence.hasSavedData
        // First run: an empty session becomes a "Default" profile and a "Personal" space.
        let session = Persistence.load(SessionRecord.self, from: Persistence.sessionFile)
            ?? SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true)
        apply(session)
        ensureDistinctSpaceIcons()
        allHistory = Persistence.load([HistoryEntry].self, from: Persistence.historyFile) ?? []
        // History from before profiles belongs to the first profile.
        if let first = profiles.first?.id, allHistory.contains(where: { $0.profileID == nil }) {
            for index in allHistory.indices where allHistory[index].profileID == nil {
                allHistory[index].profileID = first
            }
            historyDirty = true
        }
        bookmarks = Persistence.load([Bookmark].self, from: Persistence.bookmarksFile) ?? []
        archivedTabs = Persistence.load([ArchivedTab].self, from: Persistence.archiveFile) ?? []
    }

    private func apply(_ session: SessionRecord) {
        let session = session.normalized()
        profiles = (session.profiles ?? []).map { Profile(record: $0) }
        spaces = session.spaces.map { Space(record: $0) }
        selectedSpaceID = session.selectedSpaceID
        sidebarVisible = session.sidebarVisible
    }

    /// Fixed session for WrenUITests: "Personal" (profile "Default") with Today tabs Alpha, Beta,
    /// Gamma (Gamma selected), no pinned tabs and one favorite, and an empty "Work" space (profile
    /// "Work") with no favorites.
    private func seedForUITests() {
        switch UITestSupport.scenario {
        case "stress": seedStress(); return
        case "favorites": seedFavorites(); return
        case "switching": seedSwitching(); return
        case "focus": seedFocus(); return
        case "briefing": seedStress(); seedBriefingData(); return
        default: break
        }
        let defaultProfile = Profile(name: "Default")
        let workProfile = Profile(name: "Work")
        profiles = [defaultProfile, workProfile]
        let tabs = ["Alpha", "Beta", "Gamma"].map { BrowserTab(url: UITestSupport.page($0), title: $0) }
        let personal = Space(name: "Personal", colorHex: Space.palette[0], icon: Space.icons[0],
                             profileID: defaultProfile.id, tabs: tabs, selectedTabID: tabs[2].id,
                             favorites: [Bookmark(title: "Example", url: URL(string: "https://example.com/")!)])
        let work = Space(name: "Work", colorHex: Space.palette[5], icon: Space.icons[1], profileID: workProfile.id)
        spaces = [personal, work]
        selectedSpaceID = personal.id
        sidebarVisible = true
    }

    /// "Personal" with Alpha, Beta, Gamma (Gamma selected) and two favorites that open those
    /// pages, plus "Work" with a different favorite: for the favorites UI tests.
    private func seedFavorites() {
        let defaultProfile = Profile(name: "Default")
        profiles = [defaultProfile]
        let tabs = ["Alpha", "Beta", "Gamma"].map { BrowserTab(url: UITestSupport.page($0), title: $0) }
        let personal = Space(name: "Personal", colorHex: Space.palette[0], icon: Space.icons[0],
                             profileID: defaultProfile.id, tabs: tabs,
                             selectedTabID: tabs[2].id,
                             favorites: [Bookmark(title: "Fav Alpha", url: UITestSupport.page("Alpha")),
                                         Bookmark(title: "Fav Beta", url: UITestSupport.page("Beta"))])
        let work = Space(name: "Work", colorHex: Space.palette[5], icon: Space.icons[1], profileID: defaultProfile.id,
                         favorites: [Bookmark(title: "Fav Gamma", url: UITestSupport.page("Gamma"))])
        spaces = [personal, work]
        selectedSpaceID = personal.id
        sidebarVisible = true
    }

    /// Realistic load for the UI audit: eight spaces (one with a very long name, one with an
    /// emoji icon), 24 favorites with emoji, symbols, long names and unreachable sites, four
    /// pinned tabs, 55 Today tabs with long titles, and archived tabs.
    /// Two Spaces that each have a selected tab, so a switch has a page to show (and, the first time,
    /// a sleeping tab to wake). Used by the Space-switch timing test.
    private func seedSwitching() {
        seedStress()
        if let school = spaces.first(where: { $0.name == "School" }), let first = school.tabs.first {
            school.selectedTabID = first.id
        }
    }

    /// A Focus session that is already on, with the selected tab on a site from its list.
    private func seedFocus() {
        seedStress()
        spaces.first?.selectedTab?.url = URL(string: "https://distraction.example/feed")
        focus.addDomain("distraction.example")
        focus.start(minutes: nil)
    }

    private func seedStress() {
        let profile = Profile(name: "Default")
        profiles = [profile]
        func tab(_ title: String, pinned: Bool = false, folder: String? = nil) -> BrowserTab {
            BrowserTab(url: UITestSupport.page(title), title: title, isPinned: pinned, folder: folder)
        }
        let longTitle = "A really long page title that has to truncate gracefully"

        var favorites: [Bookmark] = []
        let names = ["Google", "YouTube", "Gmail", "Spotify", "GitHub", "Notion", "Figma", "Linear", "Slack", "Calendar",
                     "Maps", "Drive", "Docs", "Sheets", "Photos", "Netflix", "Reddit", "Amazon", "Wikipedia",
                     "A very long favorite name that will be truncated", "Stack Overflow", "Hacker News", "Apple"]
        for (index, name) in names.enumerated() {
            // .invalid hosts never resolve, so these show the missing-favicon letter tile.
            var bookmark = Bookmark(title: name, url: URL(string: "https://site-\(index).invalid/")!)
            if index % 7 == 3 { bookmark.customIcon = ["🎧", "📬", "🔥"][index % 3] }
            if index % 7 == 5 { bookmark.customIcon = "star.fill"; bookmark.customIconColor = "#F5C542" }
            favorites.append(bookmark)
        }
        // This favorite is the page the selected tab shows, so it renders as active.
        favorites.insert(Bookmark(title: "Current page", url: UITestSupport.page("Tab 5")), at: 2)

        let pinned = [tab("Inbox", pinned: true), tab("Calendar", pinned: true, folder: "Work"),
                      tab("Roadmap", pinned: true, folder: "Work"), tab("Music", pinned: true)]
        var today: [BrowserTab] = []
        for index in 1...55 {
            let title: String = index % 3 == 0 ? "Tab \(index) · \(longTitle)" : "Tab \(index)"
            today.append(tab(title))
        }
        let personal = Space(name: "Personal", colorHex: Space.palette[0], icon: "house.fill", profileID: profile.id,
                             pinnedTabs: pinned, tabs: today, selectedTabID: today[4].id, favorites: favorites)
        let school = Space(name: "School", colorHex: Space.palette[5], icon: "book.fill", profileID: profile.id,
                           tabs: [tab("Essay draft"), tab("Lecture notes")],
                           favorites: [Bookmark(title: "Classroom", url: URL(string: "https://site-c1.invalid/")!),
                                       Bookmark(title: "Toddle", url: URL(string: "https://site-c2.invalid/")!),
                                       Bookmark(title: "Docs", url: URL(string: "https://site-c3.invalid/")!)])
        let extra: [(name: String, icon: String, color: Int)] = [
            ("A very long space name that cannot possibly fit", "briefcase.fill", 2),
            ("Travel", "airplane", 3), ("Reading", "books.vertical.fill", 4), ("Fitness", "figure.run", 6),
            ("Music", "🎧", 1),
        ]
        var others: [Space] = []
        for item in extra {
            others.append(Space(name: item.name, colorHex: Space.palette[item.color], icon: item.icon, profileID: profile.id))
        }
        spaces = [personal, school] + others
        selectedSpaceID = personal.id
        var archive: [ArchivedTab] = []
        for index in 1...8 {
            let title: String = index % 2 == 0 ? "Archived page \(index) · \(longTitle)" : "Archived page \(index)"
            let spaceName: String = index % 3 == 0 ? "School" : "Personal"
            let age: TimeInterval = -Double(index) * 5400
            archive.append(ArchivedTab(title: title, url: UITestSupport.page("Archived \(index)"), spaceName: spaceName,
                                       archivedAt: Date().addingTimeInterval(age)))
        }
        archivedTabs = archive
        sidebarVisible = true
    }

    /// Loads a few tabs so the stress scenario shows awake and sleeping tabs side by side.
    func uiTestWakeSomeTabs() {
        guard UITestSupport.isActive, let space = currentSpace else { return }
        for tab in space.tabs.prefix(8) where tab.id != space.selectedTabID { wake(tab) }
    }

    /// What the Screen Time tracker needs to know right now.
    private func screenTimeContext() -> ScreenTimeTracker.Context {
        var context = ScreenTimeTracker.Context()
        context.appIsActive = NSApp.isActive && !NSApp.isHidden
        context.windowIsVisible = NSApp.windows.contains {
            $0.isVisible && $0.canBecomeMain && $0.occlusionState.contains(.visible)
        }
        context.idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                                      eventType: CGEventType(rawValue: ~0) ?? .null)
        focus.expireIfNeeded()
        // A page hidden behind the interruption screen isn't being used, so it doesn't count.
        let shown = peekTab ?? selectedTab
        // Private tabs are never counted per site.
        context.page = (pageBlock(for: shown) == nil && shown?.isPrivate != true) ? shown?.url : nil
        return context
    }

    /// Focus or a reached limit replaces the page with an interruption screen. Pure: safe to call
    /// from a view body.
    func pageBlock(for tab: BrowserTab?, now: Date = Date()) -> PageBlock? {
        guard let url = tab?.url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.siteHost else { return nil }
        if focus.isBlocked(host: host, at: now) { return .focus(host: host) }
        if case .reached(let scope) = limits.verdict(host: host, store: screenTime, now: now) { return .limit(scope) }
        return nil
    }

    func startFocus(minutes: Int?) {
        focus.start(minutes: minutes)
        screenTimeTracker.refresh()
    }

    func endFocus() {
        focus.end()
        screenTimeTracker.refresh()
    }

    func scheduleSave() {
        guard persists else { return }
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.saveNow(synchronously: false) }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    /// What `session.json` holds: profiles and spaces (each with its tabs and favorites).
    /// The legacy top-level `favorites` is written empty so older Wren builds, which require
    /// the key, can still read the session.
    var sessionRecord: SessionRecord {
        SessionRecord(
            version: SessionRecord.currentVersion,
            profiles: profiles.map { $0.record },
            spaces: spaces.map { $0.record },
            selectedSpaceID: selectedSpaceID,
            favorites: [],
            sidebarVisible: sidebarVisible
        )
    }

    func saveNow(synchronously: Bool = true) {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        guard persists else { return }
        Persistence.save(sessionRecord, to: Persistence.sessionFile, synchronously: synchronously)
        if historyDirty {
            historyDirty = false
            Persistence.save(allHistory, to: Persistence.historyFile, synchronously: synchronously)
        }
        if bookmarksDirty {
            bookmarksDirty = false
            Persistence.save(bookmarks, to: Persistence.bookmarksFile, synchronously: synchronously)
        }
        if archiveDirty {
            archiveDirty = false
            Persistence.save(archivedTabs, to: Persistence.archiveFile, synchronously: synchronously)
        }
    }

    // MARK: Web views

    /// `isPrivate` uses the shared ephemeral store instead of the profile's, and leaves out the
    /// extension controller and the password script. Content blocking still applies.
    func makeConfiguration(for profile: Profile, isPrivate: Bool = false) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        // Tabs only ever see their profile's storage, so logins never leak between profiles.
        configuration.websiteDataStore = isPrivate ? privateStore() : profile.dataStore
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.isFraudulentWebsiteWarningEnabled = true
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        // Identify as Safari-compatible so sites serve their full WebKit experience.
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        if contentBlocker.isEnabled, let list = contentBlocker.ruleList {
            configuration.userContentController.add(list)
        }
        if !isPrivate {
            extensions.configure(configuration)
            passwords.install(in: configuration.userContentController)
        }
        permissionBridge.install(in: configuration.userContentController)
        return configuration
    }

    // MARK: Site permissions

    /// The saved answer for the selected tab's site, if the page is an http(s) page.
    func siteOrigin(of tab: BrowserTab?) -> (key: String, profile: UUID)? {
        guard let tab, let key = SiteOrigin.key(for: tab.url), let profile = permissions.profileID(for: tab) else { return nil }
        return (key, profile)
    }

    /// Changes a saved site choice from the site controls. `nil` goes back to asking.
    func setSitePermission(_ decision: SiteDecision?, _ permission: SitePermission, for tab: BrowserTab) {
        guard let site = siteOrigin(of: tab) else { return }
        sitePermissions.set(decision, for: permission, origin: site.key, profile: site.profile)
        applySiteChange(permission, decision: decision, tab: tab)
    }

    func resetSitePermissions(for tab: BrowserTab) {
        guard let site = siteOrigin(of: tab) else { return }
        sitePermissions.resetSite(origin: site.key, profile: site.profile)
        SitePermission.allCases.forEach { applySiteChange($0, decision: nil, tab: tab) }
    }

    /// A choice that is no longer "allow" takes effect on the live page too.
    private func applySiteChange(_ permission: SitePermission, decision: SiteDecision?, tab: BrowserTab) {
        guard let webView = tab.webView else { return }
        switch permission {
        case .camera where decision != .allow: webView.setCameraCaptureState(.none, completionHandler: {})
        case .microphone where decision != .allow: webView.setMicrophoneCaptureState(.none, completionHandler: {})
        case .screenSharing where decision == .deny: permissionBridge.stopScreenShare(for: webView)
        case .notifications: permissionBridge.pushNotificationState(to: webView, decision: decision)
        default: break
        }
    }

    func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        let webView = BrowserWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = briefing.developerMode
        webView.developerActions = DeveloperMenu(isEnabled: { [weak self] in self?.briefing.developerMode ?? false },
                                                 perform: { [weak self, weak webView] action in
            guard let self, let webView else { return }
            self.perform(action, webView: webView)
        })
        return webView
    }

    private func install(_ webView: WKWebView, on tab: BrowserTab) {
        tab.attach(webView: webView, controller: WebViewController(tab: tab, state: self))
        webView.pageZoom = tab.zoom
    }

    /// Creates the tab's WKWebView if it is sleeping and restores its session.
    func wake(_ tab: BrowserTab) {
        tab.lastActive = Date()
        guard tab.webView == nil, let profile = profile(containing: tab) else { return }
        let webView = makeWebView(configuration: makeConfiguration(for: profile, isPrivate: tab.isPrivate))
        install(webView, on: tab)
        tab.showSnapshotOverlay = tab.snapshot != nil
        if let saved = tab.savedInteractionState {
            tab.savedInteractionState = nil
            webView.interactionState = saved
        } else if let url = tab.url {
            tab.pendingScrollRestore = tab.scrollY > 0 ? tab.scrollY : nil
            tab.adoptsRedirectedPinnedURL = tab.isPinned && !tab.hasLeftPinnedURL
            webView.load(URLRequest(url: url))
        } else {
            tab.showSnapshotOverlay = false
        }
    }

    /// Destroys a background tab's WKWebView, keeping URL, title, favicon, scroll position,
    /// session state and a snapshot. Never sleeps visible tabs, tabs playing media,
    /// tabs in Picture in Picture / fullscreen, tabs capturing camera/mic, or downloading tabs.
    @discardableResult
    func sleepTab(_ tab: BrowserTab) async -> Bool {
        // Private tabs never sleep: sleeping keeps a snapshot and session state, and waking would
        // need the private store to still hold their logins.
        guard !tab.isPrivate, let webView = tab.webView, !isVisible(tab) else { return false }
        guard await canSleep(tab, webView: webView) else { return false }
        if let y = await evaluateDouble("window.scrollY", in: webView) {
            tab.scrollY = y
        }
        guard tab.webView === webView, !isVisible(tab), tab.activeDownloads == 0 else { return false }
        tab.savedInteractionState = webView.interactionState as? Data
        tab.detachWebView()
        return true
    }

    private func canSleep(_ tab: BrowserTab, webView: WKWebView) async -> Bool {
        if tab.activeDownloads > 0 { return false }
        if webView.cameraCaptureState != WKMediaCaptureState.none { return false }
        if webView.microphoneCaptureState != WKMediaCaptureState.none { return false }
        if webView.fullscreenState != .notInFullscreen { return false }
        let playback: WKMediaPlaybackState = await withCheckedContinuation { continuation in
            webView.requestMediaPlaybackState { continuation.resume(returning: $0) }
        }
        if playback == .playing { return false }
        if await evaluateBool(Self.pictureInPictureScript, in: webView) == true { return false }
        return true
    }

    func evaluateDouble(_ script: String, in webView: WKWebView) async -> Double? {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                let value = (try? result.get()) as? Double
                continuation.resume(returning: value)
            }
        }
    }

    func evaluateBool(_ script: String, in webView: WKWebView) async -> Bool? {
        await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                let value = (try? result.get()) as? Bool
                continuation.resume(returning: value)
            }
        }
    }

    /// Takes a small JPEG-compressed snapshot while the tab is still on screen.
    func captureSnapshot(of tab: BrowserTab) {
        guard !tab.isPrivate, let webView = tab.webView, webView.window != nil, !tab.isLoading else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: 700)
        tab.snapshotRequest += 1
        let request = tab.snapshotRequest
        webView.takeSnapshot(with: configuration) { [weak tab] image, _ in
            guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            Task { @MainActor in
                guard let data = await Self.jpegData(from: cgImage),
                      let tab, tab.snapshotRequest == request else { return }
                tab.setSnapshot(NSImage(data: data), bytes: data.count)
            }
        }
    }

    /// JPEG encoding takes a few milliseconds, so it runs off the main thread: switching tabs or
    /// spaces snapshots the tab being left, and that must not drop frames of the transition.
    nonisolated private static func jpegData(from image: CGImage) async -> Data? {
        NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.6])
    }

    func applyPasswordSettings() {
        passwords.apply(to: (allTabs + [peekTab].compactMap { $0 }).filter { !$0.isPrivate }.compactMap(\.webView))
    }

    func applyContentBlocker() {
        guard let list = contentBlocker.ruleList else { return }
        let enabled = contentBlocker.isEnabled
        for tab in allTabs + [peekTab].compactMap({ $0 }) {
            guard let webView = tab.webView else { continue }
            let controller = webView.configuration.userContentController
            controller.remove(list)
            if enabled { controller.add(list) }
        }
    }

    func liveWebViewCount() -> Int {
        allTabs.filter { $0.webView != nil }.count
    }

    // MARK: Tabs

    func select(_ tab: BrowserTab) {
        defer { screenTimeTracker.refresh() }
        guard let space = owner(of: tab) else { return }
        let previous = selectedTab
        let previousSplit = splitTab
        closePeek()
        if let previous, previous !== tab {
            // The find bar searched the old tab: close it and clear that tab's highlight.
            if findBarVisible { hideFindBar() }
            previous.lastActive = Date()
            captureSnapshot(of: previous)
        }
        if selectedSpaceID != space.id {
            selectedSpaceID = space.id
            splitTabID = nil
        }
        if splitTabID == tab.id {
            // Selecting the split partner swaps the panes' roles.
            splitTabID = (previous !== tab) ? previous?.id : nil
        }
        space.selectedTabID = tab.id
        wake(tab)
        returnFromPictureInPicture(tab)
        for hidden in [previous, previousSplit].compactMap({ $0 }) where hidden !== tab && !isVisible(hidden) {
            autoEnterPictureInPicture(hidden)
        }
        if previous !== tab {
            extensions.tabActivated(tab, previous: previous)
            summaryTabChanged()
        }
        scheduleSave()
    }

    @discardableResult
    func newTab(url: URL?, in target: Space? = nil, select shouldSelect: Bool = true) -> BrowserTab? {
        guard let space = target ?? currentSpace else { return nil }
        let tab = BrowserTab(url: url, title: url?.host() ?? "New Tab")
        space.tabs.insert(tab, at: 0)
        extensions.tabOpened(tab)
        if shouldSelect && space === currentSpace {
            select(tab)
        } else {
            wake(tab)
        }
        scheduleSave()
        return tab
    }

    func openInNewTab(_ url: URL, from opener: BrowserTab, select shouldSelect: Bool) {
        // A link from a private tab stays private.
        if opener.isPrivate {
            newPrivateTab(url: url, in: owner(of: opener), select: shouldSelect)
        } else {
            newTab(url: url, in: owner(of: opener), select: shouldSelect)
        }
    }

    /// Adopts a WKWebView created by WebKit for window.open / target=_blank.
    func adoptPopup(_ webView: WKWebView, opener: BrowserTab, url: URL?) {
        guard let space = owner(of: opener) ?? currentSpace else { return }
        // WebKit built the popup from the opener's configuration, so a private opener's popup
        // already uses the private store; it must be listed as private too.
        let tab = BrowserTab(url: url, title: url?.host() ?? "New Tab", isPrivate: opener.isPrivate)
        if tab.isPrivate {
            space.privateTabs.append(tab)
        } else {
            space.tabs.insert(tab, at: 0)
        }
        install(webView, on: tab)
        extensions.tabOpened(tab)
        select(tab)
        scheduleSave()
    }

    func open(_ url: URL, inNewTab: Bool) {
        if inNewTab || selectedTab == nil {
            newTab(url: url)
        } else if let tab = selectedTab {
            load(url, in: tab)
        }
    }

    /// A link or HTML file handed over by macOS (Wren as the default browser, or "Open With").
    /// Only web addresses and local HTML files open; other schemes are ignored.
    func openExternal(_ url: URL) {
        let scheme = url.scheme?.lowercased()
        let isWeb = scheme == "http" || scheme == "https"
        let htmlExtensions: Set<String> = ["html", "htm", "xhtml"]
        let isHTMLFile = url.isFileURL && htmlExtensions.contains(url.pathExtension.lowercased())
        guard isWeb || isHTMLFile else { return }
        NSApp.activate(ignoringOtherApps: true)
        open(url, inNewTab: true)
    }

    func load(_ url: URL, in tab: BrowserTab) {
        tab.url = url
        tab.savedInteractionState = nil
        tab.pendingScrollRestore = nil
        tab.scrollY = 0
        if let webView = tab.webView {
            webView.load(URLRequest(url: url))
        } else {
            tab.setSnapshot(nil, bytes: 0)
            wake(tab)
        }
    }

    /// ⌘W. Like Arc, a pinned tab is unloaded rather than removed; Today tabs close.
    func closeSelectedTab() {
        if peekTab != nil {
            closePeek()
        } else if let tab = selectedTab {
            if tab.isPinned { unloadTab(tab) } else { closeTab(tab) }
        } else {
            NSApp.keyWindow?.performClose(nil)
        }
    }

    /// Removes the tab, pinned or not. ⇧⌘T brings it back to the same place.
    func closeTab(_ tab: BrowserTab, reason: ClosedReason = .closed) {
        defer { screenTimeTracker.refresh() }
        guard let space = space(containing: tab) else { return }
        // Closing the tab the find bar searches closes the find bar too (even with no tab left).
        if space.selectedTabID == tab.id, space === currentSpace, findBarVisible { hideFindBar() }
        if tab.isPrivate {
            closePrivateTab(tab, in: space)
            return
        }
        recordClosed(tab, in: space, reason: reason)
        let wasSelected = space.selectedTabID == tab.id
        if splitTabID == tab.id { splitTabID = nil }
        if iconPickerTabID == tab.id { iconPickerTabID = nil }
        if renamingTabID == tab.id { renamingTabID = nil }
        var nextIndex = 0

        if tab.isPinned {
            let index = space.pinnedTabs.firstIndex { $0 === tab } ?? 0
            closedTabs.append(ClosedTab(record: tab.record, spaceID: space.id, index: index, pinned: true))
            space.pinnedTabs.removeAll { $0 === tab }
        } else {
            let index = space.tabs.firstIndex { $0 === tab } ?? 0
            nextIndex = index
            closedTabs.append(ClosedTab(record: tab.record, spaceID: space.id, index: index))
            space.tabs.removeAll { $0 === tab }
        }
        if closedTabs.count > 50 { closedTabs.removeFirst() }
        tab.detachWebView()
        extensions.tabClosed(tab)

        if wasSelected {
            selectNextTab(in: space, near: nextIndex)
        }
        scheduleSave()
    }

    // MARK: Private tabs

    /// Every private tab, in space order.
    var privateTabs: [BrowserTab] { spaces.flatMap { $0.privateTabs } }

    /// ⇧⌘N. A private tab goes at the end of the space's Private group. `url == nil` shows the
    /// private start page.
    @discardableResult
    func newPrivateTab(url: URL? = nil, in target: Space? = nil, select shouldSelect: Bool = true) -> BrowserTab? {
        guard let space = target ?? currentSpace else { return nil }
        let tab = BrowserTab(url: url, title: url?.host() ?? "Private Tab", isPrivate: true)
        space.privateTabs.append(tab)
        if shouldSelect && space === currentSpace {
            select(tab)
        } else {
            wake(tab)
        }
        return tab
    }

    /// Closes a private tab for good: no Archive entry, nothing for ⇧⌘T. The last one to close
    /// takes the private store (cookies, logins, storage) with it.
    private func closePrivateTab(_ tab: BrowserTab, in space: Space) {
        let wasSelected = space.selectedTabID == tab.id
        let index = space.privateTabs.firstIndex { $0 === tab } ?? 0
        if splitTabID == tab.id { splitTabID = nil }
        if iconPickerTabID == tab.id { iconPickerTabID = nil }
        if renamingTabID == tab.id { renamingTabID = nil }
        space.privateTabs.removeAll { $0 === tab }
        tab.passwordPrompt = nil
        tab.detachWebView()
        releasePrivateStoreIfUnused()
        if wasSelected {
            space.selectedTabID = nil
            let next: BrowserTab? = space.privateTabs.isEmpty
                ? space.tabs.first
                : space.privateTabs[min(index, space.privateTabs.count - 1)]
            if let next {
                if space === currentSpace { select(next) } else { space.selectedTabID = next.id }
            }
        }
    }

    /// Closes every private tab in every space and drops the private store.
    func closeAllPrivateTabs() {
        defer { screenTimeTracker.refresh() }
        for space in spaces where !space.privateTabs.isEmpty {
            let closing = space.privateTabs
            let selectedWasPrivate = closing.contains { $0.id == space.selectedTabID }
            for tab in closing {
                if splitTabID == tab.id { splitTabID = nil }
                if iconPickerTabID == tab.id { iconPickerTabID = nil }
                if renamingTabID == tab.id { renamingTabID = nil }
                tab.passwordPrompt = nil
                tab.detachWebView()
            }
            space.privateTabs = []
            if selectedWasPrivate {
                space.selectedTabID = nil
                if space === currentSpace, let next = space.tabs.first ?? space.pinnedTabs.first {
                    select(next)
                }
            }
        }
        privateDataStore = nil
        forgetPrivateSummary()
        downloads.forgetPrivateDownloads()
    }

    /// Frees a pinned tab's web view but keeps it pinned (Arc's ⌘W on a pinned tab). Like Arc,
    /// a tab that wandered off its pinned URL goes back there, so it reopens where it was pinned.
    func unloadTab(_ tab: BrowserTab) {
        defer { screenTimeTracker.refresh() }
        guard let space = space(containing: tab) else { return }
        let wasSelected = space.selectedTabID == tab.id
        if splitTabID == tab.id { splitTabID = nil }
        tab.detachWebView()
        tab.setSnapshot(nil, bytes: 0)
        if tab.hasLeftPinnedURL, let home = tab.pinnedURL {
            tab.url = home
            tab.title = home.host() ?? ""
            tab.savedInteractionState = nil
            tab.pendingScrollRestore = nil
            tab.scrollY = 0
            tab.zoom = SiteZoom.level(for: home) ?? tab.zoom
            extensions.tabChanged(tab)
        }
        if wasSelected {
            selectNextTab(in: space, near: 0)
        }
        scheduleSave()
    }

    private func selectNextTab(in space: Space, near nextIndex: Int) {
        space.selectedTabID = nil
        if !space.tabs.isEmpty {
            select(space.tabs[min(nextIndex, space.tabs.count - 1)])
        }
    }

    func clearUnpinnedTabs(in space: Space) {
        let selectedWasUnpinned = space.tabs.contains { $0.id == space.selectedTabID }
        for (index, tab) in space.tabs.enumerated() {
            recordClosed(tab, in: space, reason: .cleared)
            closedTabs.append(ClosedTab(record: tab.record, spaceID: space.id, index: index))
            if splitTabID == tab.id { splitTabID = nil }
            tab.detachWebView()
            extensions.tabClosed(tab)
        }
        if closedTabs.count > 50 { closedTabs.removeFirst(closedTabs.count - 50) }
        space.tabs = []
        if selectedWasUnpinned { space.selectedTabID = nil }
        scheduleSave()
    }

    func reopenClosedTab() {
        guard let closed = closedTabs.popLast() else { return }
        // Undoing the close takes the tab back out of the Archive, so it isn't listed twice.
        if archivedTabs.contains(where: { $0.tabID == closed.record.id }) {
            archivedTabs.removeAll { $0.tabID == closed.record.id }
            archiveDirty = true
        }
        guard let space = spaces.first(where: { $0.id == closed.spaceID }) ?? currentSpace else { return }
        let tab = BrowserTab(record: closed.record, pinned: closed.pinned)
        if closed.pinned {
            space.pinnedTabs.insert(tab, at: min(closed.index, space.pinnedTabs.count))
        } else {
            space.tabs.insert(tab, at: min(closed.index, space.tabs.count))
        }
        extensions.tabOpened(tab)
        select(tab)
        scheduleSave()
    }

    func duplicate(_ tab: BrowserTab) {
        guard let url = tab.url else { return }
        let copy = tab.isPrivate ? newPrivateTab(url: url, in: owner(of: tab)) : newTab(url: url, in: owner(of: tab))
        copy?.customIcon = tab.customIcon
        copy?.customIconColor = tab.customIconColor
        copy?.customTitle = tab.customTitle
        scheduleSave()
    }

    // MARK: Renaming tabs

    var renamingTab: BrowserTab? {
        guard let renamingTabID else { return nil }
        return tab(withID: renamingTabID)
    }

    func beginRename(_ tab: BrowserTab) {
        // Favorites have no row to edit in and are saved as bookmarks, without a tab name.
        iconPickerTabID = nil
        renamingTabID = tab.id
    }

    /// Esc closes a Peek only when nothing in front of it wants Esc first: the command bar, the
    /// find bar and the inline tab rename handle their own (menu shortcuts run before them).
    var escapeClosesPeek: Bool {
        peekTab != nil && !commandBarVisible && !findBarVisible && renamingTabID == nil
    }

    func cancelRename() {
        renamingTabID = nil
    }

    /// Gives the tab its own name. An empty name, or the page's own title, goes back to the page title.
    func rename(_ tab: BrowserTab, to name: String?) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let value = (trimmed.isEmpty || trimmed == tab.pageTitle) ? nil : String(trimmed.prefix(200))
        if renamingTabID == tab.id { renamingTabID = nil }
        guard tab.customTitle != value else { return }
        tab.customTitle = value
        // Renames are rare and deliberate: write them now instead of after the debounce.
        saveNow(synchronously: false)
    }

    // MARK: Custom tab icons

    var iconPickerTab: BrowserTab? {
        guard let iconPickerTabID else { return nil }
        return tab(withID: iconPickerTabID)
    }

    func showIconPicker(for tab: BrowserTab) {
        renamingTabID = nil
        iconPickerTabID = tab.id
    }

    func hideIconPicker() {
        iconPickerTabID = nil
    }

    /// Sets (or with `nil`, resets) a tab's emoji / SF Symbol icon. The tint only applies to symbols.
    /// Favorites for the same URL in the tab's space follow the tab's icon.
    func setCustomIcon(_ icon: String?, color: String?, for tab: BrowserTab) {
        let trimmed = icon?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        let tint = value.map(SpaceIcon.isSymbol) == true ? color : nil
        withAnimation(DS.Motion.quick) {
            tab.customIcon = value
            tab.customIconColor = tint
            if let url = tab.url, let space = owner(of: tab) {
                for index in space.favorites.indices where FavoriteMatch.matches(space.favorites[index].url, url) {
                    space.favorites[index].customIcon = value
                    space.favorites[index].customIconColor = tint
                }
            }
        }
        // Icon changes are rare and deliberate: write them now instead of after the debounce.
        saveNow(synchronously: false)
    }

    func togglePin(_ tab: BrowserTab) {
        // Pinning would save the tab; private tabs stay in their own group.
        guard !tab.isPrivate, let space = space(containing: tab) else { return }
        if tab.isPinned {
            space.pinnedTabs.removeAll { $0 === tab }
            tab.isPinned = false
            tab.folder = nil
            space.tabs.insert(tab, at: 0)
        } else {
            space.tabs.removeAll { $0 === tab }
            tab.isPinned = true
            tab.pinnedURL = tab.url
            space.pinnedTabs.append(tab)
        }
        scheduleSave()
    }

    // MARK: Pinned URL (Arc's pinned-tab reset)

    /// Takes a pinned tab back to the page it was pinned on.
    func resetPinnedTab(_ tab: BrowserTab) {
        guard tab.isPinned, let home = tab.pinnedURL else { return }
        if space(containing: tab) === currentSpace, selectedTab !== tab, splitTabID != tab.id {
            select(tab)
        }
        tab.adoptsRedirectedPinnedURL = true
        load(home, in: tab)
        scheduleSave()
    }

    /// Makes the page the pinned tab is on now its new pinned URL.
    func setPinnedURLToCurrentPage(_ tab: BrowserTab) {
        guard tab.isPinned, let url = tab.url else { return }
        tab.pinnedURL = url
        scheduleSave()
    }

    func moveTabs(in space: Space, from source: IndexSet, to destination: Int) {
        space.tabs.move(fromOffsets: source, toOffset: destination)
        scheduleSave()
    }

    /// Reorders pinned tabs that are not inside a folder.
    func moveLoosePinnedTabs(in space: Space, from source: IndexSet, to destination: Int) {
        var loose = space.pinnedTabs.filter { $0.folder == nil }
        loose.move(fromOffsets: source, toOffset: destination)
        space.pinnedTabs = loose + space.pinnedTabs.filter { $0.folder != nil }
        scheduleSave()
    }

    func move(_ tab: BrowserTab, to target: Space) {
        moveTab(tab, to: target, pinned: false, before: nil)
    }

    /// Single entry point for drag and drop and "Move to Space": reorders within a section,
    /// pins/unpins (by dropping into the other section) and moves tabs across spaces.
    /// `before == nil` appends to the end of the destination section.
    func moveTab(_ tab: BrowserTab, to target: Space, pinned: Bool, before anchor: BrowserTab?) {
        guard anchor !== tab, !tab.isPrivate, let source = space(containing: tab) else { return }
        let crossSpace = source !== target
        let wasSelected = source.selectedTabID == tab.id

        if crossSpace {
            if splitTabID == tab.id { splitTabID = nil }
            if source.profileID != target.profileID {
                // Different profile = different website data store, so the web view is recreated
                // later and the page reloads with the target profile's cookies.
                if let state = tab.webView?.interactionState as? Data {
                    tab.savedInteractionState = state
                }
                tab.detachWebView()
            }
        }

        source.pinnedTabs.removeAll { $0 === tab }
        source.tabs.removeAll { $0 === tab }

        let wasPinned = tab.isPinned
        tab.isPinned = pinned
        if pinned && !wasPinned { tab.pinnedURL = tab.url }
        tab.folder = pinned ? anchor?.folder : nil

        if pinned {
            let index = anchor.flatMap { a in target.pinnedTabs.firstIndex { $0 === a } } ?? target.pinnedTabs.count
            target.pinnedTabs.insert(tab, at: index)
        } else {
            let index = anchor.flatMap { a in target.tabs.firstIndex { $0 === a } } ?? target.tabs.count
            target.tabs.insert(tab, at: index)
        }

        if crossSpace && wasSelected {
            source.selectedTabID = nil
            if source === currentSpace, let next = source.tabs.first ?? source.pinnedTabs.first {
                select(next)
            }
        }
        scheduleSave()
    }

    func tab(withID id: UUID) -> BrowserTab? {
        allTabs.first { $0.id == id }
    }

    // MARK: Drag and drop

    func beginDrag(tab: BrowserTab) {
        draggingFavoriteID = nil
        draggingTabID = tab.id
        dragStartedAt = Date()
        watchForDragEnd()
    }

    func beginDrag(favorite: Bookmark) {
        draggingTabID = nil
        draggingFavoriteID = favorite.id
        dragStartedAt = Date()
        watchForDragEnd()
    }

    /// The drag session consumes its own mouse-up, and SwiftUI reports no "drag cancelled", so a
    /// drag dropped nowhere would leave the Favorites drop zone and the Pinned hint up until the
    /// next click. While a drag is recorded this checks, four times a second, whether the button
    /// is up; two checks in a row (so a drop that is being delivered right now wins) end it.
    private func watchForDragEnd() {
        dragEndWatch?.cancel()
        dragEndWatch = Task { @MainActor [weak self] in
            var upChecks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self else { return }
                guard self.draggingTabID != nil || self.draggingFavoriteID != nil else { return }
                upChecks = NSEvent.pressedMouseButtons & 1 == 0 ? upChecks + 1 : 0
                if upChecks >= 2 {
                    self.endDrag()
                    return
                }
            }
        }
    }

    /// Recent drag-and-drop events, kept only under `-WrenUITest` so the UI test can report
    /// which drop targets saw a drag (exposed through a hidden "drop-log" element).
    @Published private(set) var uiTestDropLog: [String] = []

    func logDropEvent(_ event: String) {
        guard UITestSupport.isActive, uiTestDropLog.last != event else { return }
        uiTestDropLog.append(event)
        if uiTestDropLog.count > 40 { uiTestDropLog.removeFirst(uiTestDropLog.count - 40) }
    }

    func endDrag() {
        if draggingTabID != nil || draggingFavoriteID != nil { logDropEvent("end drag") }
        guard draggingTabID != nil || draggingFavoriteID != nil || dragStartedAt != nil else { return }
        dragEndWatch?.cancel()
        dragEndWatch = nil
        draggingTabID = nil
        draggingFavoriteID = nil
        dragStartedAt = nil
    }

    /// A drag recorded long ago is stale; drops then fall back to the pasteboard contents.
    private var dragIsFresh: Bool {
        guard let dragStartedAt else { return false }
        return Date().timeIntervalSince(dragStartedAt) < 120
    }

    var draggedTab: BrowserTab? {
        guard dragIsFresh, let id = draggingTabID else { return nil }
        return tab(withID: id)
    }

    /// True while the tab being dragged is a private one (Favorites refuse it).
    var draggingPrivateTab: Bool {
        guard let id = draggingTabID else { return false }
        return tab(withID: id)?.isPrivate == true
    }

    var draggedFavorite: Bookmark? {
        guard dragIsFresh, let id = draggingFavoriteID else { return nil }
        return favorite(withID: id)
    }

    /// A drag that ends outside any drop target never reaches a drop handler, so the next
    /// click or key press clears it. The drag session itself consumes its own mouse events.
    private func startDragEndMonitor() {
        guard dragEndMonitor == nil else { return }
        dragEndMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated { self?.endDrag() }
            return event
        }
    }

    func selectAdjacentTab(offset: Int) {
        guard let space = currentSpace else { return }
        let ordered = space.allTabs
        guard !ordered.isEmpty else { return }
        let current = ordered.firstIndex { $0.id == space.selectedTabID } ?? 0
        let next = (current + offset + ordered.count) % ordered.count
        select(ordered[next])
    }

    func selectTab(atIndex index: Int) {
        guard let space = currentSpace else { return }
        let ordered = space.allTabs
        guard !ordered.isEmpty else { return }
        // Cmd+9 always selects the last tab, like other browsers.
        let target = index >= 8 ? ordered.count - 1 : min(index, ordered.count - 1)
        select(ordered[target])
    }

    // MARK: Favorites & bookmarks

    func addToFavorites(_ tab: BrowserTab) {
        addToFavorites(tab, at: nil)
    }

    /// Adds the tab's page as a favorite of the current space at `index` (nil = end). The tab
    /// stays open. If the page already is one of the space's favorites, it moves to `index` instead.
    /// A private tab's page is never made a favorite: favorites are saved with the session.
    func addToFavorites(_ tab: BrowserTab, at index: Int?, in target: Space? = nil) {
        guard !tab.isPrivate, let url = tab.url else { return }
        addFavorite(Bookmark(title: tab.displayTitle, url: url,
                             customIcon: tab.customIcon, customIconColor: tab.customIconColor), at: index, in: target)
    }

    /// Adds a favorite to `target` (default: the current space). Other spaces are never touched.
    func addFavorite(_ bookmark: Bookmark, at index: Int?, in target: Space? = nil) {
        guard let space = target ?? currentSpace else { return }
        var item = bookmark
        var position = index ?? space.favorites.count
        if let existing = space.favorites.firstIndex(where: { FavoriteMatch.matches($0.url, bookmark.url) }) {
            // "Add to Favorites" on a page that already is one changes nothing.
            guard index != nil else { return }
            item = space.favorites.remove(at: existing)
            if existing < position { position -= 1 }
        }
        space.favorites.insert(item, at: min(max(0, position), space.favorites.count))
        scheduleSave()
    }

    /// The space whose favorites include `id`.
    func space(owningFavorite id: UUID) -> Space? {
        spaces.first { space in space.favorites.contains { $0.id == id } }
    }

    /// Reorders a favorite within its space, or with `target`, moves it into that space (a drag
    /// that switched spaces before dropping). `before == nil` moves it to the end.
    func moveFavorite(_ favorite: Bookmark, before anchor: Bookmark?, in target: Space? = nil) {
        guard anchor?.id != favorite.id, let source = space(owningFavorite: favorite.id),
              let from = source.favorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        let space = target ?? source
        let item = source.favorites.remove(at: from)
        if space !== source, space.favorites.contains(where: { $0.url == item.url }) {
            // The target space already has this page; keep its favorite.
            scheduleSave()
            return
        }
        let index = anchor.flatMap { a in space.favorites.firstIndex { $0.id == a.id } } ?? space.favorites.count
        space.favorites.insert(item, at: index)
        scheduleSave()
    }

    /// A favorite of any space (drags can end over another space's icon).
    func favorite(withID id: UUID) -> Bookmark? {
        space(owningFavorite: id)?.favorites.first { $0.id == id }
    }

    /// Removes the favorite from its own space. Other spaces are never touched.
    func removeFavorite(_ favorite: Bookmark) {
        guard let space = space(owningFavorite: favorite.id) else { return }
        space.favorites.removeAll { $0.id == favorite.id }
        scheduleSave()
    }

    /// Clicking a favorite navigates the current tab to it: no tab is created, so Today stays as
    /// it was. Only with no tab to reuse (an empty space) does the favorite open one.
    func openFavorite(_ favorite: Bookmark) {
        if let tab = selectedTab {
            closePeek()
            load(favorite.url, in: tab)
            scheduleSave()
        } else if let tab = newTab(url: favorite.url) {
            tab.customIcon = favorite.customIcon
            tab.customIconColor = favorite.customIconColor
        }
    }

    /// Opens a favorite in a new tab that carries the favorite's custom icon.
    func openFavoriteInNewTab(_ favorite: Bookmark) {
        let tab = newTab(url: favorite.url)
        tab?.customIcon = favorite.customIcon
        tab?.customIconColor = favorite.customIconColor
        scheduleSave()
    }

    @discardableResult
    func addBookmarks(_ items: [Bookmark]) -> Int {
        var known = Set(bookmarks.map { $0.url.absoluteString })
        var added = 0
        for item in items where known.insert(item.url.absoluteString).inserted {
            bookmarks.append(item)
            added += 1
        }
        if added > 0 {
            bookmarksDirty = true
            scheduleSave()
        }
        return added
    }

    func removeBookmark(_ bookmark: Bookmark) {
        bookmarks.removeAll { $0.id == bookmark.id }
        bookmarksDirty = true
        scheduleSave()
    }

    // MARK: History

    private static let historyLimit = 20_000

    /// Records a visit in the profile of the tab that made it.
    func recordHistory(url: URL, title: String, in tab: BrowserTab) {
        guard !tab.isPrivate, let profileID = profile(containing: tab)?.id else { return }
        if let index = allHistory.lastIndex(where: { $0.profileID == profileID }),
           allHistory[index].url == url, Date().timeIntervalSince(allHistory[index].date) < 60 {
            if !title.isEmpty && allHistory[index].title != title {
                allHistory[index].title = title
                historyDirty = true
            }
            return
        }
        allHistory.append(HistoryEntry(url: url, title: title, date: Date(), profileID: profileID))
        if allHistory.count > Self.historyLimit {
            allHistory.removeFirst(allHistory.count - Self.historyLimit)
        }
        historyDirty = true
        scheduleSave()
    }

    /// Adds imported entries, which keep their own `profileID`.
    @discardableResult
    func mergeHistory(_ entries: [HistoryEntry]) -> Int {
        func key(_ entry: HistoryEntry) -> String {
            "\(entry.profileID?.uuidString ?? "")|\(entry.url.absoluteString)|\(Int(entry.date.timeIntervalSince1970))"
        }
        var known = Set(allHistory.map(key))
        var added: [HistoryEntry] = []
        for entry in entries where known.insert(key(entry)).inserted {
            added.append(entry)
        }
        guard !added.isEmpty else { return 0 }
        var merged = (allHistory + added).sorted { $0.date < $1.date }
        if merged.count > Self.historyLimit {
            merged.removeFirst(merged.count - Self.historyLimit)
        }
        allHistory = merged
        historyDirty = true
        scheduleSave()
        return added.count
    }

    /// Clears the current profile's history only.
    func clearHistory() {
        guard let current = currentProfile else { return }
        removeHistory(of: current)
    }

    /// Deletes just these entries (one row, or a selection in the History window).
    func removeHistory(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        allHistory.removeAll { ids.contains($0.id) }
        historyDirty = true
        scheduleSave()
    }

    private func removeHistory(of profile: Profile) {
        allHistory.removeAll { $0.profileID == profile.id }
        historyDirty = true
        scheduleSave()
    }

    // MARK: Spaces

    /// `animated: false` is for a swipe that already slid the pages into place.
    func selectSpace(_ space: Space, animated: Bool = true) {
        guard space.id != selectedSpaceID else { return }
        PerfProbe.resetSwitchMarks()
        PerfProbe.beginSwitch(to: space.name)
        PerfProbe.measure("selectSpace") { performSelectSpace(space, animated: animated) }
        if UITestSupport.isActive { perfSummary = PerfProbe.summary }
    }

    private func performSelectSpace(_ space: Space, animated: Bool) {
        defer { screenTimeTracker.refresh() }
        let from = spaces.firstIndex { $0.id == selectedSpaceID } ?? 0
        let to = spaces.firstIndex { $0 === space } ?? 0
        spaceTransitionEdge = to >= from ? .trailing : .leading
        let hidden = [selectedTab, splitTab].compactMap { $0 }
        if let previous = selectedTab {
            previous.lastActive = Date()
            PerfProbe.measure("snapshotLeavingTab") { captureSnapshot(of: previous) }
        }
        closePeek()
        splitTabID = nil
        if findBarVisible { hideFindBar() }
        summaryTabChanged()
        iconPickerTabID = nil
        renamingTabID = nil
        // The sidebar's page slides in (or not, for a swipe that already moved it) and the tint
        // fades; both read this flag. Nothing is inserted or removed through a transition: the
        // page is simply the current space's, so it can never be left showing the old one.
        animatesSpaceChange = animated
        selectedSpaceID = space.id
        if let tab = space.selectedTab {
            let asleep = tab.webView == nil
            if asleep { PerfProbe.measure("wakeDestinationTab") { wake(tab) } } else { wake(tab) }
            PerfProbe.measure("pictureInPictureAndExtensions") {
                returnFromPictureInPicture(tab)
                extensions.tabActivated(tab, previous: hidden.first)
            }
        }
        hidden.forEach(autoEnterPictureInPicture)
        scheduleSave()
    }

    func selectSpace(atIndex index: Int) {
        guard spaces.indices.contains(index) else { return }
        selectSpace(spaces[index])
    }

    /// Moves to the neighbouring space. Returns false at either end.
    @discardableResult
    func selectAdjacentSpace(offset: Int) -> Bool {
        guard let current = spaces.firstIndex(where: { $0.id == currentSpace?.id }) else { return false }
        let next = current + offset
        guard spaces.indices.contains(next) else { return false }
        selectSpace(spaces[next])
        return true
    }

    // MARK: Archiving "Today" tabs

    nonisolated static let archiveHoursKey = "archiveAfterHours"
    nonisolated static let defaultArchiveHours = 12

    var archiveAfter: TimeInterval? {
        let hours = UserDefaults.standard.object(forKey: Self.archiveHoursKey) as? Int ?? Self.defaultArchiveHours
        return hours > 0 ? TimeInterval(hours) * 3600 : nil
    }

    /// Unpinned tabs that haven't been used for the configured period move to the archive
    /// (History › Archived). Visible tabs, tabs with media/downloads are left alone.
    func archiveStaleTodayTabs() {
        guard let limit = archiveAfter else { return }
        let now = Date()
        var changed = false
        for space in spaces {
            let stale = space.tabs.filter { tab in
                !isVisible(tab) && tab.activeDownloads == 0 && now.timeIntervalSince(tab.lastActive) >= limit
            }
            for tab in stale {
                recordClosed(tab, in: space, reason: .inactive, at: now)
                if space.selectedTabID == tab.id { space.selectedTabID = nil }
                tab.detachWebView()
                space.tabs.removeAll { $0 === tab }
                extensions.tabClosed(tab)
                changed = true
            }
        }
        if changed {
            archiveDirty = true
            scheduleSave()
        }
    }

    /// Moves a tab (pinned or not) to History › Archived and closes it.
    func archiveTab(_ tab: BrowserTab) {
        closeTab(tab, reason: .archived)
    }

    /// The one place a closed tab becomes an Archive entry. Re-closing a tab replaces its earlier
    /// entry (keyed by tab id), so archive → restore → close never lists it twice. Blank tabs
    /// (no page, or about:blank) aren't worth recovering, and Favorites are bookmarks, never tabs, so they
    /// never come through here.
    func recordClosed(_ tab: BrowserTab, in space: Space, reason: ClosedReason, at date: Date = Date()) {
        guard !tab.isPrivate, let url = tab.url, let scheme = url.scheme?.lowercased(), scheme != "about" else { return }
        archivedTabs.removeAll { $0.tabID == tab.id }
        archivedTabs.append(ArchivedTab(title: tab.displayTitle, url: url, faviconURL: tab.faviconURL,
                                        spaceName: space.name, archivedAt: date,
                                        customIcon: tab.customIcon, customIconColor: tab.customIconColor,
                                        customTitle: tab.customTitle, tabID: tab.id, spaceID: space.id,
                                        reason: reason, wasPinned: tab.isPinned))
        if archivedTabs.count > 2000 { archivedTabs.removeFirst(archivedTabs.count - 2000) }
        archiveDirty = true
        scheduleSave()
    }

    /// Reopens a closed tab in the Space it came from (the current Space if that Space is gone),
    /// and re-pins it if it was pinned.
    func restoreArchived(_ item: ArchivedTab) {
        archivedTabs.removeAll { $0.id == item.id }
        archiveDirty = true
        let target = spaces.first { $0.id == item.spaceID } ?? currentSpace
        if let tab = newTab(url: item.url, in: target) {
            tab.customIcon = item.customIcon
            tab.customIconColor = item.customIconColor
            tab.customTitle = item.customTitle
            if item.wasPinned == true, !tab.isPinned { togglePin(tab) }
        }
        scheduleSave()
    }

    func clearArchive() {
        archivedTabs = []
        archiveDirty = true
        scheduleSave()
    }

    /// The first default icon no space uses yet.
    func nextSpaceIcon() -> String {
        let used = Set(spaces.map(\.icon))
        return Space.icons.first { !used.contains($0) } ?? Space.icons[spaces.count % Space.icons.count]
    }

    /// Gives spaces still on a generic placeholder icon (person, school, circle) a distinct one.
    func ensureDistinctSpaceIcons() {
        for space in spaces where Space.genericIcons.contains(space.icon) {
            space.icon = nextSpaceIcon()
        }
    }

    /// What Tidy did, for the feedback line under the button.
    struct TidyResult: Equatable {
        var archived = 0
        var regrouped = false
        var message: String {
            switch (archived, regrouped) {
            case (0, false): return "Already tidy"
            case (0, true): return "Grouped tabs by site"
            case (let n, false): return "Archived \(n) duplicate tab\(n == 1 ? "" : "s")"
            case (let n, true): return "Archived \(n) duplicate\(n == 1 ? "" : "s"), grouped by site"
            }
        }
    }

    /// Tidy, for one Space only: duplicate Today tabs (same page) are archived, keeping the
    /// selected one (else the first), then what is left is grouped by site. Pinned tabs, Favorites,
    /// the selected/split tab and tabs with downloads running are never closed; History is untouched.
    @discardableResult
    func tidyTabs(in space: Space) -> TidyResult {
        var result = TidyResult()
        var keeperByPage: [String: BrowserTab] = [:]
        for tab in space.tabs {
            guard let key = Self.pageKey(tab.url) else { continue }
            if let kept = keeperByPage[key] {
                if tab.id == space.selectedTabID { keeperByPage[key] = tab; _ = kept }
            } else {
                keeperByPage[key] = tab
            }
        }
        let duplicates = space.tabs.filter { tab in
            guard let key = Self.pageKey(tab.url), let keeper = keeperByPage[key], keeper !== tab else { return false }
            return tab.id != splitTabID && tab.activeDownloads == 0
        }
        for tab in duplicates {
            closeTab(tab, reason: .tidied)
            result.archived += 1
        }

        var order: [String] = []
        var groups: [String: [BrowserTab]] = [:]
        for tab in space.tabs {
            let key = tab.url?.host() ?? ""
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(tab)
        }
        let regrouped = order.flatMap { groups[$0] ?? [] }
        if regrouped.map(\.id) != space.tabs.map(\.id) {
            space.tabs = regrouped
            result.regrouped = true
        }
        scheduleSave()
        return result
    }

    /// A page's identity for duplicate detection: the URL without its fragment.
    nonisolated static func pageKey(_ url: URL?) -> String? {
        guard let url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        parts.fragment = nil
        return parts.string
    }

    /// Tidy from the sidebar button: runs it and shows what happened for a moment.
    func tidyAndReport(in space: Space) {
        tidyFeedback = tidyTabs(in: space).message
        tidyFeedbackTask?.cancel()
        tidyFeedbackTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            self?.tidyFeedback = nil
        }
    }

    @discardableResult
    func addSpace(name: String, colorHex: String, icon: String, profile: Profile) -> Space {
        let space = Space(name: name, colorHex: colorHex, icon: icon, profileID: profile.id)
        spaces.append(space)
        selectSpace(space)
        scheduleSave()
        return space
    }

    func updateSpace(_ space: Space, name: String, colorHex: String, icon: String, profile: Profile) {
        space.name = name
        space.colorHex = colorHex
        space.icon = icon
        setProfile(profile, for: space)
        objectWillChange.send()
        scheduleSave()
    }

    /// Moves a space to another profile. Its tabs are unloaded and reload under the new
    /// profile's storage; the visible ones right away, the rest when they are next selected.
    func setProfile(_ profile: Profile, for space: Space) {
        guard space.profileID != profile.id, profiles.contains(where: { $0 === profile }) else { return }
        // Private tabs use the private store whatever the profile, so they keep their pages.
        for tab in space.allTabs where !tab.isPrivate {
            if let webView = tab.webView, let url = webView.url { tab.url = url }
            // WebKit session state belongs to the old profile's pages, so start fresh from the URL.
            tab.savedInteractionState = nil
            tab.pendingScrollRestore = nil
            tab.setSnapshot(nil, bytes: 0)
            tab.detachWebView()
        }
        space.profileID = profile.id
        if space === currentSpace {
            if let tab = space.selectedTab { wake(tab) }
            if let tab = splitTab { wake(tab) }
        }
        scheduleSave()
    }

    func deleteSpace(_ space: Space) {
        guard spaces.count > 1, let index = spaces.firstIndex(where: { $0 === space }) else { return }
        let wasCurrent = currentSpace === space
        for tab in space.allTabs {
            tab.detachWebView()
            extensions.tabClosed(tab)
        }
        spaces.remove(at: index)
        releasePrivateStoreIfUnused()
        if wasCurrent {
            selectedSpaceID = nil
            selectSpace(spaces[max(0, index - 1)])
        }
        // The space's profile and its website data stay; delete the profile in Settings › Profiles.
        scheduleSave()
    }

    // MARK: Profiles

    @discardableResult
    func addProfile(name: String) -> Profile {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = Profile(name: trimmed.isEmpty ? "Profile \(profiles.count + 1)" : trimmed)
        profiles.append(profile)
        scheduleSave()
        return profile
    }

    func renameProfile(_ profile: Profile, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        profile.name = trimmed
        objectWillChange.send()
        scheduleSave()
    }

    /// A profile can only be deleted while no space uses it (so the last profile always stays).
    func canDeleteProfile(_ profile: Profile) -> Bool {
        spaces(using: profile).isEmpty && profiles.count > 1
    }

    /// Deletes the profile, its history and its cookies and website data on disk.
    func deleteProfile(_ profile: Profile) {
        guard canDeleteProfile(profile), let index = profiles.firstIndex(where: { $0 === profile }) else { return }
        removeHistory(of: profile)
        sitePermissions.forgetProfile(profile.id)
        profiles.remove(at: index)
        let storeID = profile.id
        profile.releaseDataStore()
        scheduleSave()
        guard persists else { return }
        Task {
            // Give WebKit a moment to release the store before deleting it from disk.
            try? await Task.sleep(for: .seconds(2))
            try? await WKWebsiteDataStore.remove(forIdentifier: storeID)
        }
    }

    func clearWebsiteData(for profile: Profile) async {
        let store = profile.dataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }

    /// The Wren profile that holds data imported from an Arc profile directory. Arc's "Default"
    /// profile maps to the first Wren profile; other Arc profiles get a profile of their own.
    /// Only `creating: true` changes anything: it records the mapping and makes missing profiles.
    func profile(forArcProfile name: String, creating: Bool) -> Profile? {
        if let existing = profiles.first(where: { $0.arcProfile == name }) { return existing }
        if name == "Default", let first = profiles.first, first.arcProfile == nil {
            if creating {
                first.arcProfile = name
                scheduleSave()
            }
            return first
        }
        guard creating else { return nil }
        let profile = addProfile(name: name)
        profile.arcProfile = name
        return profile
    }

    /// Records that `profile` holds an Arc profile's data, unless another profile already does.
    func adoptArcProfile(_ name: String, for profile: Profile) {
        guard profile.arcProfile == nil, !profiles.contains(where: { $0.arcProfile == name }) else { return }
        profile.arcProfile = name
        scheduleSave()
    }

    /// Website data stores that should receive cookies imported from an Arc profile. Sessions
    /// migrated from before profiles can have several profiles for one Arc profile.
    func dataStores(forArcProfile name: String) -> [WKWebsiteDataStore] {
        let matching = profiles.filter { $0.arcProfile == name }
        if !matching.isEmpty { return matching.map { $0.dataStore } }
        return profile(forArcProfile: name, creating: false).map { [$0.dataStore] } ?? []
    }

    // MARK: Split view

    func openSplit(with tab: BrowserTab) {
        guard let space = currentSpace, space.allTabs.contains(where: { $0 === tab }), tab !== selectedTab else { return }
        splitTabID = tab.id
        wake(tab)
    }

    func closeSplit() {
        splitTab?.lastActive = Date()
        splitTabID = nil
    }

    func toggleSplit() {
        if splitTabID != nil {
            closeSplit()
            return
        }
        guard let space = currentSpace, let selected = selectedTab else { return }
        if let partner = space.tabs.first(where: { $0 !== selected }) ?? space.pinnedTabs.first(where: { $0 !== selected }) {
            openSplit(with: partner)
        }
    }

    // MARK: UI commands

    func toggleSidebar() {
        sidebarVisible.toggle()
        scheduleSave()
    }

    func showCommandBar(newTab: Bool, scope: CommandBarScope = .all, text: String? = nil) {
        commandBarScope = scope
        commandBarOpensNewTab = newTab || selectedTab == nil
        commandBarInitialText = text ?? ((commandBarOpensNewTab || scope != .all) ? "" : (selectedTab?.url?.absoluteString ?? ""))
        commandBarToken = UUID()
        commandBarVisible = true
    }

    /// ⌘T: opens the bar for a new tab, or closes it if it is already open.
    func toggleCommandBar() {
        if commandBarVisible { hideCommandBar() } else { showCommandBar(newTab: true) }
    }

    func hideCommandBar() {
        guard commandBarVisible else { return }
        commandBarVisible = false
        // Esc / ⌘T hands the keyboard back to the page.
        if let webView = selectedTab?.webView {
            Task { @MainActor [weak webView] in
                guard let webView, let window = webView.window else { return }
                window.makeFirstResponder(webView)
            }
        }
    }

    func copyCurrentLink() {
        guard let url = selectedTab?.url else { return }
        copyToPasteboard(url.absoluteString)
    }

    func goBack() { selectedTab?.webView?.goBack() }
    func goForward() { selectedTab?.webView?.goForward() }
    func stopLoading() { selectedTab?.webView?.stopLoading() }

    func reload(_ tab: BrowserTab? = nil) {
        guard let tab = tab ?? selectedTab else { return }
        if let webView = tab.webView {
            webView.reload()
        } else {
            wake(tab)
        }
    }

    /// Bypasses the cache (⇧⌘R).
    func reloadFromOrigin() {
        guard let tab = selectedTab else { return }
        if let webView = tab.webView {
            webView.reloadFromOrigin()
        } else {
            wake(tab)
        }
    }

    // MARK: Zoom

    /// Safari's zoom steps.
    nonisolated static let zoomLevels: [Double] = [0.5, 0.67, 0.75, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]

    func zoomIn() {
        guard let tab = selectedTab else { return }
        setZoom(Self.zoomLevels.first { $0 > tab.zoom + 0.001 } ?? Self.zoomLevels.last!, for: tab)
    }

    func zoomOut() {
        guard let tab = selectedTab else { return }
        setZoom(Self.zoomLevels.last { $0 < tab.zoom - 0.001 } ?? Self.zoomLevels.first!, for: tab)
    }

    func resetZoom() {
        guard let tab = selectedTab else { return }
        setZoom(1, for: tab)
    }

    /// Zoom is remembered per site, like Chrome and Arc: every open tab on the same site follows.
    func setZoom(_ level: Double, for tab: BrowserTab) {
        if tab.isPrivate {
            // Remembering a site's zoom would record that it was visited: only this tab changes.
            tab.zoom = level
            tab.webView?.pageZoom = level
            showZoomHUD()
            return
        }
        SiteZoom.set(level, for: tab.url)
        let site = SiteZoom.key(for: tab.url)
        for other in allTabs where other === tab || (!other.isPrivate && site != nil && SiteZoom.key(for: other.url) == site) {
            other.zoom = level
            other.webView?.pageZoom = level
        }
        showZoomHUD()
        scheduleSave()
    }

    /// Applies the site's remembered zoom after a navigation commits.
    func applySiteZoom(to tab: BrowserTab, webView: WKWebView) {
        guard let level = SiteZoom.level(for: webView.url) else { return }
        if tab.zoom != level { tab.zoom = level }
        if webView.pageZoom != level { webView.pageZoom = level }
    }

    func showZoomHUD() {
        zoomHUDVisible = true
        scheduleZoomHUDHide()
    }

    /// The HUD stays while the pointer is over it.
    func setZoomHUDHovered(_ hovered: Bool) {
        zoomHUDHovered = hovered
        if hovered {
            zoomHUDHideItem?.cancel()
        } else {
            scheduleZoomHUDHide()
        }
    }

    private func scheduleZoomHUDHide() {
        zoomHUDHideItem?.cancel()
        guard !zoomHUDHovered else { return }
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.zoomHUDVisible = false }
        }
        zoomHUDHideItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: item)
    }

    // MARK: Print, export and save

    func printPage() {
        guard let tab = selectedTab, let webView = tab.webView, let window = webView.window else { return }
        let operation = webView.printOperation(with: Self.printInfo())
        operation.jobTitle = tab.displayTitle
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        operation.printPanel.options.formUnion([.showsPaperSize, .showsOrientation, .showsScaling, .showsPreview])
        // WebKit's print view starts with a zero frame; without one the pages come out blank.
        operation.view?.frame = webView.bounds
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    func showPageSetup() {
        NSApp.runPageLayout(nil)
    }

    /// Paginated PDF, through the same print path as ⌘P.
    func exportPDF() {
        guard let tab = selectedTab, let webView = tab.webView, let window = webView.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = Self.fileName(for: tab) + ".pdf"
        panel.beginSheetModal(for: window) { [weak webView] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let webView, let window = webView.window else { return }
                let info = Self.printInfo()
                info.jobDisposition = .save
                info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL.rawValue] = url
                let operation = webView.printOperation(with: info)
                operation.jobTitle = tab.displayTitle
                operation.showsPrintPanel = false
                operation.showsProgressPanel = true
                operation.view?.frame = webView.bounds
                operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
            }
        }
    }

    /// Saves the page as a Safari web archive (.webarchive), which keeps images and styles.
    func savePageAs() {
        guard let tab = selectedTab, let webView = tab.webView, let window = webView.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.webArchive]
        panel.nameFieldStringValue = Self.fileName(for: tab) + ".webarchive"
        panel.beginSheetModal(for: window) { [weak webView] response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                webView?.createWebArchiveData { result in
                    do {
                        try result.get().write(to: url, options: .atomic)
                    } catch {
                        Task { @MainActor in
                            if let window = NSApp.keyWindow { NSAlert(error: error).beginSheetModal(for: window) }
                        }
                    }
                }
            }
        }
    }

    private static func printInfo() -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = false
        return info
    }

    private static func fileName(for tab: BrowserTab) -> String {
        let name = tab.displayTitle
            .components(separatedBy: CharacterSet(charactersIn: "/:\\\n"))
            .joined(separator: "-")
            .trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Page" : String(name.prefix(120))
    }

    // MARK: Peek

    nonisolated static let peekFromPinnedKey = "peekLinksFromPinnedTabs"

    /// Like Arc, links from a pinned or favorite tab to another site open in a Peek instead of
    /// navigating that tab away.
    func shouldPeek(_ url: URL?, from tab: BrowserTab) -> Bool {
        guard tab.isPinned, !tab.isPrivate, tab !== peekTab, let url, let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              UserDefaults.standard.object(forKey: Self.peekFromPinnedKey) as? Bool ?? true else { return false }
        return !URLParser.isSameSite(url, tab.url)
    }

    /// Opens `url` in a Peek using the website data of the opener's space's profile.
    func openPeek(_ url: URL, from opener: BrowserTab?) {
        defer { screenTimeTracker.refresh() }
        // A Peek uses the profile's store, so a link from a private tab opens as a private tab.
        if let opener, opener.isPrivate {
            newPrivateTab(url: url, in: owner(of: opener))
            return
        }
        guard let space = opener.flatMap({ self.owner(of: $0) }) ?? peekSpace ?? currentSpace else { return }
        let webView = makeWebView(configuration: makeConfiguration(for: profile(for: space)))
        showPeek(webView, url: url, space: space)
        webView.load(URLRequest(url: url))
    }

    /// Shows a web view WebKit created for window.open (sized sign-in popups, "Open Link in Peek").
    /// Returns false when the opener is the Peek itself, so the caller opens a tab instead.
    @discardableResult
    func adoptPeek(_ webView: WKWebView, opener: BrowserTab, url: URL?) -> Bool {
        guard opener !== peekTab, !opener.isPrivate, let space = owner(of: opener) ?? currentSpace else { return false }
        showPeek(webView, url: url, space: space)
        return true
    }

    private var peekSpace: Space? {
        guard let peekSpaceID else { return nil }
        return spaces.first { $0.id == peekSpaceID }
    }

    private func showPeek(_ webView: WKWebView, url: URL?, space: Space) {
        closePeek()
        let tab = BrowserTab(url: url, title: url?.host() ?? "")
        install(webView, on: tab)
        peekSpaceID = space.id
        withAnimation(DS.Motion.surface) { peekTab = tab }
    }

    func closePeek() {
        defer { screenTimeTracker.refresh() }
        guard let tab = peekTab else { return }
        withAnimation(DS.Motion.quick) { peekTab = nil }
        peekSpaceID = nil
        tab.webView?.stopLoading()
        Task { @MainActor [tab] in
            // Let the card fade out with its page still showing, then free the web view.
            try? await Task.sleep(for: .milliseconds(250))
            tab.detachWebView()
        }
    }

    /// Turns the Peek into a regular Today tab, keeping its page and back/forward history.
    func expandPeek() {
        guard let tab = peekTab, let space = peekSpace ?? currentSpace else { return }
        peekTab = nil
        peekSpaceID = nil
        space.tabs.insert(tab, at: 0)
        withAnimation(DS.Motion.standard) { select(tab) }
        scheduleSave()
    }

    // MARK: Picture in Picture

    nonisolated static let autoPictureInPictureKey = "autoPictureInPicture"

    /// Toggles the page's main video in or out of Picture in Picture. Returns "entered",
    /// "exited" or "none".
    nonisolated static let togglePictureInPictureScript = """
    (() => {
      const videos = Array.from(document.querySelectorAll('video'));
      const inPiP = videos.filter((v) => v.webkitPresentationMode === 'picture-in-picture');
      if (inPiP.length || document.pictureInPictureElement) {
        inPiP.forEach((v) => v.webkitSetPresentationMode('inline'));
        if (document.pictureInPictureElement) { document.exitPictureInPicture(); }
        return 'exited';
      }
      const area = (v) => { const r = v.getBoundingClientRect(); return r.width * r.height; };
      const candidates = videos.filter((v) => !v.disablePictureInPicture && v.readyState > 0 && area(v) > 0);
      const playing = candidates.filter((v) => !v.paused && !v.ended);
      const video = (playing.length ? playing : candidates).sort((a, b) => area(b) - area(a))[0];
      if (!video) { return 'none'; }
      if (video.webkitSupportsPresentationMode && video.webkitSupportsPresentationMode('picture-in-picture')) {
        video.webkitSetPresentationMode('picture-in-picture');
      } else {
        video.requestPictureInPicture();
      }
      return 'entered';
    })()
    """

    /// Only a video that is playing with sound and is reasonably large: not muted autoplay
    /// loops or ads.
    nonisolated static let autoPictureInPictureScript = """
    (() => {
      if (document.pictureInPictureElement) { return false; }
      const area = (v) => { const r = v.getBoundingClientRect(); return r.width * r.height; };
      const video = Array.from(document.querySelectorAll('video'))
        .filter((v) => !v.paused && !v.ended && !v.muted && v.volume > 0 && !v.disablePictureInPicture &&
          v.readyState > 2 && area(v) >= 200 * 120 && v.webkitPresentationMode !== 'picture-in-picture')
        .sort((a, b) => area(b) - area(a))[0];
      if (!video || !video.webkitSupportsPresentationMode || !video.webkitSupportsPresentationMode('picture-in-picture')) {
        return false;
      }
      video.webkitSetPresentationMode('picture-in-picture');
      return true;
    })()
    """

    nonisolated static let exitPictureInPictureScript = """
    (() => {
      for (const v of document.querySelectorAll('video')) {
        if (v.webkitPresentationMode === 'picture-in-picture') { v.webkitSetPresentationMode('inline'); }
      }
      if (document.pictureInPictureElement) { document.exitPictureInPicture(); }
    })()
    """

    var autoPictureInPictureEnabled: Bool {
        UserDefaults.standard.object(forKey: Self.autoPictureInPictureKey) as? Bool ?? true
    }

    /// ⌥⌘P: the focused tab (or the Peek) toggles Picture in Picture for its main video.
    func togglePictureInPicture() {
        guard let tab = peekTab ?? selectedTab, let webView = tab.webView else {
            NSSound.beep()
            return
        }
        webView.evaluateJavaScript(Self.togglePictureInPictureScript, in: nil, in: .defaultClient) { [weak tab] result in
            let outcome = (try? result.get()) as? String
            Task { @MainActor in
                tab?.autoPictureInPicture = false
                if outcome == nil || outcome == "none" { NSSound.beep() }
            }
        }
    }

    /// Switching away from a tab whose video is playing moves the video into Picture in Picture.
    private func autoEnterPictureInPicture(_ tab: BrowserTab) {
        guard autoPictureInPictureEnabled, let webView = tab.webView else { return }
        webView.evaluateJavaScript(Self.autoPictureInPictureScript, in: nil, in: .defaultClient) { [weak tab] result in
            let entered = (try? result.get()) as? Bool ?? false
            Task { @MainActor in
                if entered { tab?.autoPictureInPicture = true }
            }
        }
    }

    /// Coming back to a tab Wren put into Picture in Picture puts the video back in the page.
    private func returnFromPictureInPicture(_ tab: BrowserTab) {
        guard tab.autoPictureInPicture else { return }
        tab.autoPictureInPicture = false
        tab.webView?.evaluateJavaScript(Self.exitPictureInPictureScript, in: nil, in: .defaultClient, completionHandler: nil)
    }

    // MARK: Find on page

    func showFindBar() {
        guard selectedTab != nil else { return }
        findBarVisible = true
        findFocusToken = UUID()
    }

    func hideFindBar() {
        findBarVisible = false
        findNotFound = false
        selectedTab?.webView?.evaluateJavaScript("window.getSelection().removeAllRanges()", in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// `restart` searches from the top of the page (used while typing).
    func find(backwards: Bool, restart: Bool = false) {
        guard let webView = selectedTab?.webView, !findText.isEmpty else {
            findNotFound = false
            return
        }
        let text = findText
        if restart {
            webView.evaluateJavaScript("window.getSelection().removeAllRanges()", in: nil, in: .defaultClient) { [weak self, weak webView] _ in
                Task { @MainActor in
                    guard let self, let webView else { return }
                    self.performFind(text, backwards: backwards, in: webView)
                }
            }
        } else {
            performFind(text, backwards: backwards, in: webView)
        }
    }

    private func performFind(_ text: String, backwards: Bool, in webView: WKWebView) {
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.caseSensitive = false
        configuration.wraps = true
        webView.find(text, configuration: configuration) { [weak self] result in
            let found = result.matchFound
            Task { @MainActor in self?.findNotFound = !found }
        }
    }
}
