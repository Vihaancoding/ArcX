import SwiftUI
import AppKit
import WebKit
import UniformTypeIdentifiers

enum CommandBarScope {
    case all
    case spaces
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
    @Published var spaces: [Space] = []
    @Published var selectedSpaceID: UUID?
    @Published var favorites: [Bookmark] = []
    @Published private(set) var bookmarks: [Bookmark] = []
    @Published private(set) var history: [HistoryEntry] = []
    @Published var sidebarVisible = true

    @Published var commandBarVisible = false
    @Published private(set) var commandBarOpensNewTab = true
    @Published private(set) var commandBarInitialText = ""
    @Published private(set) var commandBarToken = UUID()
    @Published private(set) var commandBarScope: CommandBarScope = .all

    /// Direction the sidebar slides when switching spaces.
    @Published private(set) var spaceTransitionEdge: Edge = .trailing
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

    /// The sidebar tab or favorite being dragged right now, recorded when the drag starts so
    /// drops can resolve it without waiting on the pasteboard. Cleared on drop, or on the next
    /// mouse-down / key-down if the drag was cancelled.
    @Published private(set) var draggingTabID: UUID?
    @Published private(set) var draggingFavoriteID: UUID?
    private(set) var dragStartedAt: Date?
    private var dragEndMonitor: Any?

    let downloads = DownloadManager()
    let contentBlocker = ContentBlocker()
    let sleepManager = TabSleepManager()
    let swipe = SpaceSwipeController()
    let extensions = ExtensionManager()

    private var saveWorkItem: DispatchWorkItem?
    private var historyDirty = false
    private var bookmarksDirty = false
    private var archiveDirty = false
    private var started = false

    nonisolated static let pictureInPictureScript = """
    (() => {
      if (document.pictureInPictureElement) { return true; }
      for (const v of document.querySelectorAll('video')) {
        if (v.webkitPresentationMode === 'picture-in-picture') { return true; }
      }
      return false;
    })()
    """

    init() {
        restore()
        downloads.state = self
        sleepManager.state = self
        swipe.state = self
        extensions.state = self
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

    var allTabs: [BrowserTab] { spaces.flatMap { $0.allTabs } }

    func space(containing tab: BrowserTab) -> Space? {
        spaces.first { space in space.allTabs.contains { $0 === tab } }
    }

    /// A tab is visible when it's the selected tab of the current space or its split partner.
    func isVisible(_ tab: BrowserTab) -> Bool {
        guard let space = currentSpace, space.allTabs.contains(where: { $0 === tab }) else { return false }
        return space.selectedTabID == tab.id || splitTabID == tab.id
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
        swipe.start()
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
        if let session = Persistence.load(SessionRecord.self, from: Persistence.sessionFile) {
            spaces = session.spaces.map { Space(record: $0) }
            selectedSpaceID = session.selectedSpaceID
            favorites = session.favorites
            sidebarVisible = session.sidebarVisible
        }
        if spaces.isEmpty {
            let space = Space(name: "Personal", colorHex: Space.palette[0], icon: "person.fill")
            spaces = [space]
        }
        if !spaces.contains(where: { $0.id == selectedSpaceID }) {
            selectedSpaceID = spaces.first?.id
        }
        history = Persistence.load([HistoryEntry].self, from: Persistence.historyFile) ?? []
        bookmarks = Persistence.load([Bookmark].self, from: Persistence.bookmarksFile) ?? []
        archivedTabs = Persistence.load([ArchivedTab].self, from: Persistence.archiveFile) ?? []
    }

    /// Fixed session for ArcXUITests: "Personal" with Today tabs Alpha, Beta, Gamma (Gamma
    /// selected), no pinned tabs, one favorite, and an empty "Work" space.
    private func seedForUITests() {
        let tabs = ["Alpha", "Beta", "Gamma"].map { BrowserTab(url: UITestSupport.page($0), title: $0) }
        let personal = Space(name: "Personal", colorHex: Space.palette[0], icon: "person.fill",
                             tabs: tabs, selectedTabID: tabs[2].id)
        let work = Space(name: "Work", colorHex: Space.palette[5], icon: "briefcase.fill")
        spaces = [personal, work]
        selectedSpaceID = personal.id
        favorites = [Bookmark(title: "Example", url: URL(string: "https://example.com/")!)]
        sidebarVisible = true
    }

    func scheduleSave() {
        saveWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.saveNow(synchronously: false) }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    func saveNow(synchronously: Bool = true) {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        let session = SessionRecord(
            version: 1,
            spaces: spaces.map { $0.record },
            selectedSpaceID: selectedSpaceID,
            favorites: favorites,
            sidebarVisible: sidebarVisible
        )
        Persistence.save(session, to: Persistence.sessionFile, synchronously: synchronously)
        if historyDirty {
            historyDirty = false
            Persistence.save(history, to: Persistence.historyFile, synchronously: synchronously)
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

    func makeConfiguration(for space: Space) -> WKWebViewConfiguration {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = space.dataStore
        configuration.allowsAirPlayForMediaPlayback = true
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.isFraudulentWebsiteWarningEnabled = true
        configuration.defaultWebpagePreferences.preferredContentMode = .desktop
        // Identify as Safari-compatible so sites serve their full WebKit experience.
        configuration.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15"
        if contentBlocker.isEnabled, let list = contentBlocker.ruleList {
            configuration.userContentController.add(list)
        }
        extensions.configure(configuration)
        return configuration
    }

    func makeWebView(configuration: WKWebViewConfiguration) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.allowsBackForwardNavigationGestures = true
        webView.allowsMagnification = true
        webView.isInspectable = true
        return webView
    }

    private func install(_ webView: WKWebView, on tab: BrowserTab) {
        tab.attach(webView: webView, controller: WebViewController(tab: tab, state: self))
        webView.pageZoom = tab.zoom
    }

    /// Creates the tab's WKWebView if it is sleeping and restores its session.
    func wake(_ tab: BrowserTab) {
        tab.lastActive = Date()
        guard tab.webView == nil, let space = space(containing: tab) else { return }
        let webView = makeWebView(configuration: makeConfiguration(for: space))
        install(webView, on: tab)
        tab.showSnapshotOverlay = tab.snapshot != nil
        if let saved = tab.savedInteractionState {
            tab.savedInteractionState = nil
            webView.interactionState = saved
        } else if let url = tab.url {
            tab.pendingScrollRestore = tab.scrollY > 0 ? tab.scrollY : nil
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
        guard let webView = tab.webView, !isVisible(tab) else { return false }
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
        guard let webView = tab.webView, webView.window != nil, !tab.isLoading else { return }
        let configuration = WKSnapshotConfiguration()
        configuration.snapshotWidth = NSNumber(value: 700)
        webView.takeSnapshot(with: configuration) { [weak tab] image, _ in
            guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
            let rep = NSBitmapImageRep(cgImage: cgImage)
            guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.6]) else { return }
            Task { @MainActor in
                tab?.setSnapshot(NSImage(data: data), bytes: data.count)
            }
        }
    }

    func applyContentBlocker() {
        guard let list = contentBlocker.ruleList else { return }
        let enabled = contentBlocker.isEnabled
        for tab in allTabs {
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
        guard let space = space(containing: tab) else { return }
        let previous = selectedTab
        if let previous, previous !== tab {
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
        if previous !== tab { extensions.tabActivated(tab, previous: previous) }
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
        newTab(url: url, in: space(containing: opener), select: shouldSelect)
    }

    /// Adopts a WKWebView created by WebKit for window.open / target=_blank.
    func adoptPopup(_ webView: WKWebView, opener: BrowserTab, url: URL?) {
        guard let space = space(containing: opener) ?? currentSpace else { return }
        let tab = BrowserTab(url: url, title: url?.host() ?? "New Tab")
        space.tabs.insert(tab, at: 0)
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
        if let tab = selectedTab {
            if tab.isPinned { unloadTab(tab) } else { closeTab(tab) }
        } else {
            NSApp.keyWindow?.performClose(nil)
        }
    }

    /// Removes the tab, pinned or not. ⇧⌘T brings it back to the same place.
    func closeTab(_ tab: BrowserTab) {
        guard let space = space(containing: tab) else { return }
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

    /// Frees a pinned tab's web view but keeps it pinned (Arc's ⌘W on a pinned tab). Like Arc,
    /// a tab that wandered off its pinned URL goes back there, so it reopens where it was pinned.
    func unloadTab(_ tab: BrowserTab) {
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
        let copy = newTab(url: url, in: space(containing: tab))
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
        iconPickerTabID = nil
        renamingTabID = tab.id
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
    /// Favorites for the same URL follow the tab's icon.
    func setCustomIcon(_ icon: String?, color: String?, for tab: BrowserTab) {
        let trimmed = icon?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        let tint = value.map(SpaceIcon.isSymbol) == true ? color : nil
        withAnimation(DS.Motion.quick) {
            tab.customIcon = value
            tab.customIconColor = tint
            if let url = tab.url {
                for index in favorites.indices where favorites[index].url == url {
                    favorites[index].customIcon = value
                    favorites[index].customIconColor = tint
                }
            }
        }
        // Icon changes are rare and deliberate: write them now instead of after the debounce.
        saveNow(synchronously: false)
    }

    func togglePin(_ tab: BrowserTab) {
        guard let space = space(containing: tab) else { return }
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
        guard anchor !== tab, let source = space(containing: tab) else { return }
        let crossSpace = source !== target
        let wasSelected = source.selectedTabID == tab.id

        if crossSpace {
            if splitTabID == tab.id { splitTabID = nil }
            if let state = tab.webView?.interactionState as? Data {
                tab.savedInteractionState = state
            }
            // Different space = different website data store, so the web view is recreated later.
            tab.detachWebView()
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
    }

    func beginDrag(favorite: Bookmark) {
        draggingTabID = nil
        draggingFavoriteID = favorite.id
        dragStartedAt = Date()
    }

    /// Recent drag-and-drop events, kept only under `-ArcXUITest` so the UI test can report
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

    /// Adds the tab's page as a favorite at `index` (nil = end). The tab stays open.
    /// If the page already is a favorite, that favorite moves to `index` instead.
    func addToFavorites(_ tab: BrowserTab, at index: Int?) {
        guard let url = tab.url else { return }
        addFavorite(Bookmark(title: tab.displayTitle, url: url,
                             customIcon: tab.customIcon, customIconColor: tab.customIconColor), at: index)
    }

    func addFavorite(_ bookmark: Bookmark, at index: Int?) {
        var item = bookmark
        var target = index ?? favorites.count
        if let existing = favorites.firstIndex(where: { $0.url == bookmark.url }) {
            // "Add to Favorites" on a page that already is one changes nothing.
            guard index != nil else { return }
            item = favorites.remove(at: existing)
            if existing < target { target -= 1 }
        }
        favorites.insert(item, at: min(max(0, target), favorites.count))
        scheduleSave()
    }

    /// Reorders favorites. `before == nil` moves the favorite to the end.
    func moveFavorite(_ favorite: Bookmark, before anchor: Bookmark?) {
        guard anchor?.id != favorite.id, let from = favorites.firstIndex(where: { $0.id == favorite.id }) else { return }
        let item = favorites.remove(at: from)
        let index = anchor.flatMap { a in favorites.firstIndex { $0.id == a.id } } ?? favorites.count
        favorites.insert(item, at: index)
        scheduleSave()
    }

    func favorite(withID id: UUID) -> Bookmark? {
        favorites.first { $0.id == id }
    }

    func removeFavorite(_ favorite: Bookmark) {
        favorites.removeAll { $0.id == favorite.id }
        scheduleSave()
    }

    func openFavorite(_ favorite: Bookmark) {
        if let existing = currentSpace?.allTabs.first(where: { $0.url?.host() == favorite.url.host() && $0.url == favorite.url }) {
            select(existing)
        } else {
            openFavoriteInNewTab(favorite)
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

    func recordHistory(url: URL, title: String) {
        if let last = history.last, last.url == url, Date().timeIntervalSince(last.date) < 60 {
            if !title.isEmpty && last.title != title {
                history[history.count - 1].title = title
                historyDirty = true
            }
            return
        }
        history.append(HistoryEntry(url: url, title: title, date: Date()))
        if history.count > Self.historyLimit {
            history.removeFirst(history.count - Self.historyLimit)
        }
        historyDirty = true
        scheduleSave()
    }

    @discardableResult
    func mergeHistory(_ entries: [HistoryEntry]) -> Int {
        var known = Set(history.map { "\($0.url.absoluteString)|\(Int($0.date.timeIntervalSince1970))" })
        var added: [HistoryEntry] = []
        for entry in entries where known.insert("\(entry.url.absoluteString)|\(Int(entry.date.timeIntervalSince1970))").inserted {
            added.append(entry)
        }
        guard !added.isEmpty else { return 0 }
        var merged = (history + added).sorted { $0.date < $1.date }
        if merged.count > Self.historyLimit {
            merged.removeFirst(merged.count - Self.historyLimit)
        }
        history = merged
        historyDirty = true
        scheduleSave()
        return added.count
    }

    func clearHistory() {
        history = []
        historyDirty = true
        scheduleSave()
    }

    // MARK: Spaces

    func selectSpace(_ space: Space) {
        guard space.id != selectedSpaceID else { return }
        let from = spaces.firstIndex { $0.id == selectedSpaceID } ?? 0
        let to = spaces.firstIndex { $0 === space } ?? 0
        spaceTransitionEdge = to >= from ? .trailing : .leading
        let previousTab = selectedTab
        if let previous = previousTab {
            previous.lastActive = Date()
            captureSnapshot(of: previous)
        }
        splitTabID = nil
        findBarVisible = false
        iconPickerTabID = nil
        renamingTabID = nil
        selectedSpaceID = space.id
        if let tab = space.selectedTab {
            wake(tab)
            extensions.tabActivated(tab, previous: previousTab)
        }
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
                if let url = tab.url {
                    archivedTabs.append(ArchivedTab(title: tab.displayTitle, url: url, faviconURL: tab.faviconURL,
                                                    spaceName: space.name, archivedAt: now,
                                                    customIcon: tab.customIcon, customIconColor: tab.customIconColor,
                                                    customTitle: tab.customTitle))
                }
                if space.selectedTabID == tab.id { space.selectedTabID = nil }
                tab.detachWebView()
                space.tabs.removeAll { $0 === tab }
                extensions.tabClosed(tab)
                changed = true
            }
        }
        if archivedTabs.count > 2000 { archivedTabs.removeFirst(archivedTabs.count - 2000) }
        if changed {
            archiveDirty = true
            scheduleSave()
        }
    }

    /// Moves a tab (pinned or not) to History › Archived and closes it.
    func archiveTab(_ tab: BrowserTab) {
        guard let space = space(containing: tab) else { return }
        if let url = tab.url {
            archivedTabs.append(ArchivedTab(title: tab.displayTitle, url: url, faviconURL: tab.faviconURL,
                                            spaceName: space.name, archivedAt: Date(),
                                            customIcon: tab.customIcon, customIconColor: tab.customIconColor,
                                            customTitle: tab.customTitle))
            if archivedTabs.count > 2000 { archivedTabs.removeFirst(archivedTabs.count - 2000) }
            archiveDirty = true
        }
        closeTab(tab)
    }

    func restoreArchived(_ item: ArchivedTab) {
        archivedTabs.removeAll { $0.id == item.id }
        archiveDirty = true
        let tab = newTab(url: item.url)
        tab?.customIcon = item.customIcon
        tab?.customIconColor = item.customIconColor
        tab?.customTitle = item.customTitle
        scheduleSave()
    }

    func clearArchive() {
        archivedTabs = []
        archiveDirty = true
        scheduleSave()
    }

    @discardableResult
    func addSpace(name: String, colorHex: String, icon: String) -> Space {
        let space = Space(name: name, colorHex: colorHex, icon: icon)
        spaces.append(space)
        selectSpace(space)
        scheduleSave()
        return space
    }

    func updateSpace(_ space: Space, name: String, colorHex: String, icon: String) {
        space.name = name
        space.colorHex = colorHex
        space.icon = icon
        objectWillChange.send()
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
        if wasCurrent {
            selectedSpaceID = nil
            selectSpace(spaces[max(0, index - 1)])
        }
        let storeID = space.dataStoreID
        space.releaseDataStore()
        scheduleSave()
        Task {
            // Give WebKit a moment to release the store before deleting it from disk.
            try? await Task.sleep(for: .seconds(2))
            try? await WKWebsiteDataStore.remove(forIdentifier: storeID)
        }
    }

    func clearWebsiteData(for space: Space) async {
        let store = space.dataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: types, modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }

    /// Website data stores that should receive cookies imported from an Arc profile.
    func dataStores(forArcProfile profile: String) -> [WKWebsiteDataStore] {
        let matching = spaces.filter { $0.arcProfile == profile }
        if !matching.isEmpty { return matching.map { $0.dataStore } }
        if profile == "Default", let current = currentSpace { return [current.dataStore] }
        return []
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

    func showCommandBar(newTab: Bool, scope: CommandBarScope = .all) {
        commandBarScope = scope
        commandBarOpensNewTab = newTab || selectedTab == nil
        commandBarInitialText = (commandBarOpensNewTab || scope == .spaces) ? "" : (selectedTab?.url?.absoluteString ?? "")
        commandBarToken = UUID()
        commandBarVisible = true
    }

    func hideCommandBar() {
        commandBarVisible = false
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
        SiteZoom.set(level, for: tab.url)
        let site = SiteZoom.key(for: tab.url)
        for other in allTabs where other === tab || (site != nil && SiteZoom.key(for: other.url) == site) {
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
