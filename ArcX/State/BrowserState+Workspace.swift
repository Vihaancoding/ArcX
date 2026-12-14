import SwiftUI
import AppKit
import WebKit
import EventKit

/// A note being written for a page.
struct NoteDraft: Identifiable, Equatable {
    var id = UUID()
    var url: URL
    var pageTitle: String
    /// The note being edited, or nil for a new one.
    var editingID: UUID?
    var text = ""
}

/// Morning Briefing, reading queue, notes, quick capture, saved sessions, tab tools and developer tools.
extension BrowserState {
    var currentProfileID: UUID? { currentProfile?.id }

    // MARK: UI test seed

    /// UI tests only (`-ArcXScenario briefing`): a populated briefing so screenshots show real layouts.
    /// The feed items are fixed sample data for the test, never shown outside it.
    func seedBriefingData() {
        guard UITestSupport.isActive, let profile = currentProfileID else { return }
        let now = Date()
        workspace.capture(.priority, text: "Finish the quarterly report", profileID: profile, now: now.addingTimeInterval(-300))
        workspace.capture(.priority, text: "Reply to the design review", profileID: profile, now: now.addingTimeInterval(-200))
        workspace.capture(.task, text: "Book flights", profileID: profile, now: now)
        workspace.addReading(url: URL(string: "https://example.com/swift-concurrency")!, title: "A tour of Swift concurrency", profileID: profile, now: now.addingTimeInterval(-86_400))
        workspace.addReading(url: URL(string: "https://example.org/webkit")!, title: "How WebKit isolates content processes", profileID: profile, now: now.addingTimeInterval(-3_600))
        // Notes and duplicate detection are for web pages, so these tabs use (unresolvable) http addresses.
        let docURL = URL(string: "https://notes.invalid/doc")!
        workspace.saveNote(id: nil, url: docURL, pageTitle: "Design doc", text: "Compare this with the draft from Monday.", profileID: profile)
        if let space = currentSpace {
            let entries = space.allTabs.prefix(3).compactMap { tab in
                tab.url.map { SavedSession.Entry(url: $0, title: tab.displayTitle, spaceName: space.name, spaceID: space.id, pinned: tab.isPinned) }
            }
            workspace.saveSession(name: "Morning research", entries: Array(entries), profileID: profile, now: now.addingTimeInterval(-7_200))
            // A duplicate (so "needs attention" has something real) and a closed tab (so the Archive row has one).
            if let doc = newTab(url: docURL, in: space, select: true) { doc.title = "Design doc" }
            _ = newTab(url: URL(string: "https://notes.invalid/doc#again")!, in: space, select: false)
            if let old = newTab(url: UITestSupport.page("Old research"), in: space, select: false) {
                old.title = "Old research"
                closeTab(old)
            }
        }
        if let feed = workspace.addFeed(URL(string: "https://example.com/feed.xml")!) {
            let items = [("Sample headline one", 5_400.0), ("Sample headline two", 18_000.0), ("Sample headline three", 90_000.0)].enumerated().map { index, entry in
                FeedItem(id: "seed-\(index)", title: entry.0, link: URL(string: "https://example.com/article-\(index)")!,
                         published: now.addingTimeInterval(-entry.1), feedID: feed.id, source: "Sample Feed")
            }
            workspace.updateFeed(feed, title: "Sample Feed", cache: FeedCacheEntry(items: items, fetchedAt: now, error: nil))
        }
        limits.dailyMinutes = 60
        screenTime.add(seconds: 47 * 60, host: "example.com", on: now)
    }

    // MARK: Opening links from other apps

    /// A link or HTML file sent to ArcX by macOS (clicked in Mail, a Terminal `open`, etc.). Only web
    /// addresses and local HTML files are accepted; anything else is ignored.
    func openExternal(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "http", "https":
            guard url.host() != nil else { return }
            open(url, inNewTab: true)
        case "file":
            guard ["html", "htm", "xhtml"].contains(url.pathExtension.lowercased()) else { return }
            if let tab = newTab(url: url) {
                // A file needs read access to its folder to load its own images and styles.
                tab.webView?.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
            }
        default:
            return
        }
        NSApp.activate()
    }

    // MARK: Notices

    func showNotice(_ text: String) {
        notice = text
        noticeTask?.cancel()
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard !Task.isCancelled else { return }
            self?.notice = nil
        }
    }

    // MARK: Morning Briefing

    func showBriefing() {
        guard briefing.enabled else { return }
        hideCommandBar()
        // The page gives up the keyboard so typing goes to the briefing.
        NSApp.keyWindow?.makeFirstResponder(nil)
        withAnimation(DS.Motion.surface) { briefingVisible = true }
        refreshBriefingData()
    }

    func hideBriefing() {
        guard briefingVisible else { return }
        withAnimation(DS.Motion.surface) { briefingVisible = false }
        if let webView = selectedTab?.webView {
            Task { @MainActor [weak webView] in
                guard let webView, let window = webView.window else { return }
                window.makeFirstResponder(webView)
            }
        }
    }

    func toggleBriefing() {
        if briefingVisible { hideBriefing() } else { showBriefing() }
    }

    /// Feeds (only the ones that are due) and the calendar, when the briefing opens. No timers.
    func refreshBriefingData(force: Bool = false) {
        if briefing.showFeed { feeds.refreshDue(store: workspace, force: force) }
        Task { await agenda.refresh(settings: briefing) }
    }

    /// First launch of the day, when the user asked for it. Not in UI tests unless they ask.
    func launchBriefingIfDue() {
        if UITestSupport.isActive {
            guard UITestSupport.argument("-ArcXBriefing") == "auto" else { return }
            briefing.autoShow = true
        }
        if briefing.takeDailyShow() {
            Task { @MainActor [weak self] in self?.showBriefing() }
        }
    }

    /// The switch for a day source. Turning it on asks macOS for access, once, here.
    func setAgendaSource(_ source: DayAgenda.Source, on enabled: Bool) {
        if source == .calendar { briefing.calendarOn = enabled } else { briefing.remindersOn = enabled }
        Task {
            if enabled, agenda.status(for: source) == .notDetermined { _ = await agenda.requestAccess(for: source) }
            await agenda.refresh(settings: briefing)
        }
    }

    func requestAgendaAccess(_ source: DayAgenda.Source) async {
        _ = await agenda.requestAccess(for: source)
        await agenda.refresh(settings: briefing)
    }

    // MARK: Reading queue and capture

    @discardableResult
    func saveToReadingQueue(_ url: URL, title: String) -> Bool {
        guard let item = workspace.addReading(url: url, title: title, profileID: currentProfileID) else {
            showNotice("Only web pages can be saved to the Reading Queue")
            return false
        }
        showNotice(item.savedAt.timeIntervalSinceNow > -2 ? "Saved to Reading Queue" : "Already in your Reading Queue")
        return true
    }

    func saveCurrentPageToReadingQueue() {
        guard let tab = selectedTab, let url = tab.url else {
            showNotice("There is no page to save")
            return
        }
        saveToReadingQueue(url, title: tab.displayTitle)
    }

    /// Quick Capture: `kind` and text in, saved, one line of confirmation.
    func quickCapture(_ kind: CaptureItem.Kind, text: String) {
        var link: URL?
        if kind == .link {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            link = URLParser.url(from: trimmed).flatMap { PageIdentity.key($0) != nil ? $0 : nil }
            if link == nil, let page = selectedTab?.url, trimmed.isEmpty { link = page }
        }
        if let item = workspace.capture(kind, text: kind == .link ? (selectedTab?.displayTitle ?? text) : text,
                                        url: link, profileID: currentProfileID) {
            if kind == .link, let url = item.url { workspace.addReading(url: url, title: item.text, profileID: currentProfileID) }
            showNotice("Captured \(kind.label.lowercased())")
        } else {
            showNotice("Nothing to capture")
        }
    }

    func capturePage() {
        guard let tab = selectedTab, let url = tab.url, PageIdentity.key(url) != nil else {
            showNotice("There is no page to capture")
            return
        }
        workspace.capture(.link, text: tab.displayTitle, url: url, profileID: currentProfileID)
        showNotice("Captured page")
    }

    /// Opens a saved page. A new tab, unless it is already open in this Space (then that one).
    func openSaved(_ url: URL, inNewTab: Bool = true) {
        hideBriefing()
        if let existing = currentSpace?.allTabs.first(where: { PageIdentity.key($0.url) == PageIdentity.key(url) && PageIdentity.key(url) != nil }) {
            select(existing)
        } else {
            open(url, inNewTab: inNewTab)
        }
    }

    // MARK: Notes

    func beginNote(for tab: BrowserTab? = nil) {
        guard let tab = tab ?? selectedTab, let url = tab.url, PageIdentity.key(url) != nil else {
            showNotice("Notes attach to web pages")
            return
        }
        hideBriefing()
        noteDraft = NoteDraft(url: url, pageTitle: tab.displayTitle)
    }

    func editNote(_ note: PageNote) {
        noteDraft = NoteDraft(url: note.url, pageTitle: note.pageTitle, editingID: note.id, text: note.text)
    }

    func saveNoteDraft() {
        guard let draft = noteDraft else { return }
        workspace.saveNote(id: draft.editingID, url: draft.url, pageTitle: draft.pageTitle, text: draft.text,
                           profileID: currentProfileID)
        noteDraft = nil
    }

    // MARK: Saved sessions

    /// Saves the tabs of the current Space (pinned and Today) under a name.
    @discardableResult
    func saveSession(named name: String) -> Bool {
        guard let space = currentSpace else { return false }
        let entries = space.allTabs.compactMap { tab -> SavedSession.Entry? in
            guard let url = tab.url, PageIdentity.key(url) != nil else { return nil }
            return SavedSession.Entry(url: url, title: tab.displayTitle, spaceName: space.name, spaceID: space.id, pinned: tab.isPinned)
        }
        guard workspace.saveSession(name: name, entries: entries, profileID: space.profileID) != nil else {
            showNotice(entries.isEmpty ? "No web pages to save in this Space" : "Give the session a name")
            return false
        }
        showNotice("Saved session “\(name)”")
        return true
    }

    /// Reopens a session's tabs as new tabs. Nothing is replaced or closed, and a page that is
    /// already open in the Space it belongs to is skipped (`skipOpen`) rather than opened twice.
    @discardableResult
    func restoreSession(_ session: SavedSession, skipOpen: Bool = true) -> (opened: Int, skipped: Int) {
        var opened = 0, skipped = 0
        for entry in session.entries.reversed() {
            let target = spaces.first { $0.id == entry.spaceID && $0.profileID == session.profileID }
                ?? currentSpace
            guard let target, target.profileID == session.profileID || session.profileID == nil else { skipped += 1; continue }
            if skipOpen, let key = PageIdentity.key(entry.url),
               target.allTabs.contains(where: { PageIdentity.key($0.url) == key }) {
                skipped += 1
                continue
            }
            if let tab = newTab(url: entry.url, in: target, select: false, loadNow: false) {
                if tab.title.isEmpty || tab.title == entry.url.host() { tab.title = entry.title }
                opened += 1
            }
        }
        showNotice(skipped > 0 ? "Restored \(opened) tabs, skipped \(skipped) already open" : "Restored \(opened) tabs")
        return (opened, skipped)
    }

    // MARK: Tab tools

    func duplicateTabGroups() -> [DuplicateGroup] {
        TabTools.duplicateGroups(in: spaces, profileID: currentProfileID, selected: selectedTab,
                                 protecting: splitTabID.map { [$0] } ?? [])
    }

    /// Asks first, then closes the extra copies. The tab you are on, pinned tabs and the split partner stay.
    func confirmCloseDuplicates() {
        let groups = duplicateTabGroups()
        guard !groups.isEmpty else {
            showNotice("No duplicate tabs")
            return
        }
        let extras = groups.flatMap(\.extras)
        let alert = NSAlert()
        alert.messageText = "Close \(extras.count) duplicate tab\(extras.count == 1 ? "" : "s")?"
        alert.informativeText = "One tab stays open for each page: " + groups.prefix(4).map { $0.keep.displayTitle }.joined(separator: ", ")
            + (groups.count > 4 ? ", …" : "") + ". Closed tabs go to the Archive."
        alert.addButton(withTitle: "Close Duplicates")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        closeDuplicates(groups)
    }

    func closeDuplicates(_ groups: [DuplicateGroup]) {
        for tab in groups.flatMap(\.extras) { closeTab(tab, reason: .tidied) }
        showNotice("Closed duplicate tabs")
    }

    func staleTabList(now: Date = Date()) -> [BrowserTab] {
        BriefingInsights.staleTabs(in: spaces, profileID: currentProfileID, now: now,
                                   protecting: splitTabID.map { [$0] } ?? [])
    }

    /// Offers to archive tabs untouched for a week. Asks first; they stay in the Archive.
    func confirmArchiveStaleTabs() {
        let stale = staleTabList()
        guard !stale.isEmpty else {
            showNotice("No stale tabs")
            return
        }
        let alert = NSAlert()
        alert.messageText = "Archive \(stale.count) tab\(stale.count == 1 ? "" : "s") you haven't used in a week?"
        alert.informativeText = "They move to the Archive (Library › Archive) and can be reopened. Pinned tabs and the tab you are on stay."
        alert.addButton(withTitle: "Archive Tabs")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for tab in stale { closeTab(tab, reason: .inactive) }
        showNotice("Archived \(stale.count) tab\(stale.count == 1 ? "" : "s")")
    }

    func showTabSearch() { showCommandBar(newTab: false, scope: .tabs) }

    // MARK: Developer tools

    func openDevPanel(_ tab: DevPanelTab) {
        guard briefing.developerMode else { return }
        withAnimation(DS.Motion.standard) { devPanel = tab }
    }

    func closeDevPanel() { withAnimation(DS.Motion.standard) { devPanel = nil } }

    func toggleDevPanel(_ tab: DevPanelTab) {
        if devPanel == tab { closeDevPanel() } else { openDevPanel(tab) }
    }

    /// Developer Mode on or off, for the inspector and for web views that already exist.
    func applyDeveloperMode() {
        for tab in allTabs { tab.webView?.isInspectable = briefing.developerMode }
        if !briefing.developerMode {
            devPanel = nil
            viewport = nil
        }
        diagnostics.isRecording = briefing.developerMode
    }

    func perform(_ action: DevAction, tab: BrowserTab? = nil) {
        perform(action, webView: (tab ?? selectedTab)?.webView)
    }

    func perform(_ action: DevAction, webView: WKWebView?) {
        guard briefing.developerMode else { return }
        let tab = webView.flatMap { view in allTabs.first { $0.webView === view } } ?? selectedTab
        switch action {
        case .inspect:
            guard let webView else { return showNotice("Open a page first") }
            if !WebInspector.show(webView) {
                showNotice("Right-click the page and choose Inspect Element")
            }
        case .reload:
            reload(tab)
        case .hardReload:
            if let webView { webView.reloadFromOrigin() } else if let tab { wake(tab) }
        case .viewSource:
            openDevPanel(.source)
        case .copyURL:
            guard let url = tab?.url else { return showNotice("No page address") }
            copyToPasteboard(url.absoluteString)
            showNotice("Copied page URL")
        case .copyTitleAndURL:
            guard let tab, let url = tab.url else { return showNotice("No page address") }
            copyToPasteboard("\(tab.displayTitle)\n\(url.absoluteString)")
            showNotice("Copied title and URL")
        case .openInNewTab:
            guard let url = tab?.url else { return }
            newTab(url: url)
        case .openInSplit:
            guard let url = tab?.url, let fresh = newTab(url: url, select: false) else { return }
            openSplit(with: fresh)
        case .clearSiteData:
            if let tab { confirmClearSiteData(for: tab) }
        case .diagnostics:
            openDevPanel(.diagnostics)
        }
    }

    /// Cookies, caches and storage for this site's domain, in this tab's profile only.
    func confirmClearSiteData(for tab: BrowserTab) {
        guard let host = tab.url?.host(), let profile = profile(containing: tab) else { return }
        let alert = NSAlert()
        alert.messageText = "Clear data for \(host)?"
        alert.informativeText = "This removes cookies, cache and stored data for this site in the “\(profile.name)” profile. You will be signed out of it. Other sites and profiles are not affected."
        alert.addButton(withTitle: "Clear Data")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let store = profile.dataStore
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            let matching = records.filter { host == $0.displayName || host.hasSuffix("." + $0.displayName) }
            store.removeData(ofTypes: types, for: matching) {
                Task { @MainActor in
                    self?.showNotice(matching.isEmpty ? "No stored data for \(host)" : "Cleared data for \(host)")
                    self?.reload(tab)
                }
            }
        }
    }

    /// The loaded page's source (WebKit's web archive main resource), capped for display.
    func loadPageSource(for tab: BrowserTab?) async -> Result<String, PageSourceError> {
        guard let webView = tab?.webView else { return .failure(.noPage) }
        let data: Data? = await withCheckedContinuation { continuation in
            webView.createWebArchiveData { result in continuation.resume(returning: try? result.get()) }
        }
        guard let data, let text = PageSource.mainResource(fromArchive: data) else { return .failure(.unavailable) }
        return .success(text)
    }

    func setViewport(_ size: ViewportSize?) {
        withAnimation(DS.Motion.standard) { viewport = size }
    }
}

enum PageSourceError: Error {
    case noPage, unavailable

    var message: String {
        switch self {
        case .noPage: return "There is no loaded page. Open one, then view its source."
        case .unavailable: return "WebKit could not provide this page's source."
        }
    }
}
