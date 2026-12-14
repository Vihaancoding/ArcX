import XCTest
import EventKit
@testable import ArcX

@MainActor
final class WorkspaceStoreTests: XCTestCase {
    private let profile = UUID()
    private let other = UUID()
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func url(_ s: String) -> URL { URL(string: s)! }

    // MARK: Page identity

    func testPageIdentityIgnoresFragmentWwwSchemeSlashAndTracking() {
        let a = PageIdentity.key(url("https://www.Example.com/post/?utm_source=x&id=7#top"))
        let b = PageIdentity.key(url("http://example.com/post?id=7"))
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, PageIdentity.key(url("https://example.com/post?id=8")))
        XCTAssertEqual(PageIdentity.key(url("https://example.com/")), PageIdentity.key(url("https://example.com")))
        XCTAssertNil(PageIdentity.key(url("data:text/html,hi")))
        XCTAssertNil(PageIdentity.key(url("about:blank")))
        XCTAssertNil(PageIdentity.key(nil))
    }

    // MARK: Reading queue

    func testReadingQueueDedupesSearchesAndCompletes() {
        let store = WorkspaceStore(fileURL: nil)
        let first = store.addReading(url: url("https://example.com/a"), title: "Alpha", profileID: profile, now: t0)
        let again = store.addReading(url: url("https://www.example.com/a#x"), title: "Alpha again", profileID: profile, now: t0)
        XCTAssertEqual(first?.id, again?.id, "the same page isn't queued twice")
        store.addReading(url: url("https://example.org/b"), title: "Beta", profileID: profile, now: t0.addingTimeInterval(10))
        store.addReading(url: url("https://example.com/a"), title: "Other profile", profileID: other, now: t0)
        XCTAssertNil(store.addReading(url: url("about:blank"), title: "x", profileID: profile), "only web pages")

        XCTAssertEqual(store.readingQueue(profileID: profile).map(\.title), ["Beta", "Alpha"], "newest first")
        XCTAssertEqual(store.readingQueue(profileID: profile, query: "alp").map(\.title), ["Alpha"])
        XCTAssertEqual(store.readingQueue(profileID: profile, query: "example.org").map(\.title), ["Beta"], "searches addresses too")
        XCTAssertEqual(store.readingQueue(profileID: other).count, 1, "profiles are separate")

        store.setCompleted(first!, true, now: t0.addingTimeInterval(20))
        XCTAssertEqual(store.readingQueue(profileID: profile).map(\.title), ["Beta", "Alpha"])
        XCTAssertTrue(store.readingQueue(profileID: profile).last!.isCompleted, "completed items go last")
        store.removeReading(first!)
        XCTAssertEqual(store.readingQueue(profileID: profile).map(\.title), ["Beta"])
    }

    // MARK: Notes

    func testNotesAttachToNormalizedPageAndStaySeparatePerProfile() {
        let store = WorkspaceStore(fileURL: nil)
        let note = store.saveNote(id: nil, url: url("https://example.com/doc?utm_campaign=x"), pageTitle: "Doc", text: " first ",
                                  profileID: profile, now: t0)
        XCTAssertEqual(note?.text, "first")
        XCTAssertEqual(store.notes(forPage: url("http://www.example.com/doc/#intro"), profileID: profile).count, 1)
        XCTAssertTrue(store.notes(forPage: url("https://example.com/doc"), profileID: other).isEmpty)

        store.saveNote(id: note!.id, url: note!.url, pageTitle: "Doc", text: "edited", profileID: profile, now: t0.addingTimeInterval(5))
        XCTAssertEqual(store.notes(forPage: note!.url, profileID: profile).first?.text, "edited")
        XCTAssertEqual(store.searchNotes("EDIT", profileID: profile).count, 1)
        XCTAssertTrue(store.searchNotes("edit", profileID: other).isEmpty)

        store.saveNote(id: note!.id, url: note!.url, pageTitle: "Doc", text: "   ", profileID: profile)
        XCTAssertTrue(store.notes(forPage: note!.url, profileID: profile).isEmpty, "an emptied note is deleted")
        XCTAssertNil(store.saveNote(id: nil, url: url("data:text/html,x"), pageTitle: "", text: "n", profileID: profile))
    }

    // MARK: Captures and priorities

    func testPrioritiesAreAtMostThreeOldestFirstAndDoneOnesLeave() {
        let store = WorkspaceStore(fileURL: nil)
        for (index, text) in ["one", "two", "three", "four"].enumerated() {
            store.capture(.priority, text: text, profileID: profile, now: t0.addingTimeInterval(Double(index)))
        }
        store.capture(.task, text: "a task", profileID: profile, now: t0)
        XCTAssertEqual(store.priorities(profileID: profile).map(\.text), ["one", "two", "three"])
        store.setDone(store.priorities(profileID: profile)[0], true)
        XCTAssertEqual(store.priorities(profileID: profile).map(\.text), ["two", "three", "four"])
        XCTAssertEqual(store.openTasks(profileID: profile).count, 1)
        XCTAssertTrue(store.priorities(profileID: other).isEmpty)
        XCTAssertNil(store.capture(.note, text: "   ", profileID: profile), "empty captures are refused")
        XCTAssertEqual(store.captures(profileID: profile, query: "TASK").count, 1, "captures are searchable")
    }

    // MARK: Sessions and feeds

    func testSessionsRequireANameAndTabs() {
        let store = WorkspaceStore(fileURL: nil)
        let entry = SavedSession.Entry(url: url("https://example.com"), title: "Ex", spaceName: "Personal", spaceID: nil, pinned: false)
        XCTAssertNil(store.saveSession(name: "  ", entries: [entry], profileID: profile))
        XCTAssertNil(store.saveSession(name: "Empty", entries: [], profileID: profile))
        let saved = store.saveSession(name: "Research", entries: [entry], profileID: profile)
        XCTAssertEqual(store.sessions(profileID: profile).map(\.name), ["Research"])
        XCTAssertTrue(store.sessions(profileID: other).isEmpty)
        store.deleteSession(saved!)
        XCTAssertTrue(store.sessions(profileID: profile).isEmpty)
    }

    func testFeedsAcceptOnlyNewWebAddressesAndKeepStaleItemsOnFailure() {
        let store = WorkspaceStore(fileURL: nil)
        XCTAssertNil(store.addFeed(url("file:///etc/passwd")))
        XCTAssertNil(store.addFeed(url("ftp://example.com/feed")))
        let feed = store.addFeed(url("https://example.com/feed.xml"))
        XCTAssertNotNil(feed)
        XCTAssertNil(store.addFeed(url("https://example.com/feed.xml")), "no duplicates")
        let item = FeedItem(id: "1", title: "Hello", link: url("https://example.com/1"), published: t0, feedID: feed!.id, source: "Ex")
        store.updateFeed(feed!, title: "Example", cache: FeedCacheEntry(items: [item], fetchedAt: t0, error: nil))
        XCTAssertEqual(store.data.feeds.first?.displayName, "Example")
        XCTAssertEqual(store.feedItems().map(\.title), ["Hello"])
        store.removeFeed(feed!)
        XCTAssertTrue(store.feedItems().isEmpty)
        XCTAssertNil(store.cache(for: feed!))
    }

    // MARK: Persistence

    func testEverythingSurvivesARestart() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("workspace-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = WorkspaceStore(fileURL: file)
        store.addReading(url: url("https://example.com/a"), title: "Alpha", profileID: profile, now: t0)
        store.saveNote(id: nil, url: url("https://example.com/a"), pageTitle: "Alpha", text: "remember", profileID: profile, now: t0)
        store.capture(.priority, text: "ship it", profileID: profile, now: t0)
        store.saveSession(name: "S", entries: [.init(url: url("https://example.com"), title: "E", spaceName: "P", spaceID: nil, pinned: true)],
                          profileID: profile, now: t0)
        let feed = try XCTUnwrap(store.addFeed(url("https://example.com/feed")))
        store.updateFeed(feed, title: "Feed", cache: FeedCacheEntry(items: [], fetchedAt: t0, error: "boom"))
        store.flush()

        let reopened = WorkspaceStore(fileURL: file)
        XCTAssertEqual(reopened.readingQueue(profileID: profile).map(\.title), ["Alpha"])
        XCTAssertEqual(reopened.notes(forPage: url("https://example.com/a"), profileID: profile).map(\.text), ["remember"])
        XCTAssertEqual(reopened.priorities(profileID: profile).map(\.text), ["ship it"])
        XCTAssertEqual(reopened.sessions(profileID: profile).first?.entries.first?.pinned, true)
        XCTAssertEqual(reopened.cache(for: feed)?.error, "boom")
        XCTAssertEqual(reopened.data.feeds.first?.displayName, "Feed")
    }

    func testACorruptFileStartsEmptyInsteadOfCrashing() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("workspace-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data("not json".utf8).write(to: file)
        XCTAssertEqual(WorkspaceStore(fileURL: file).data, WorkspaceData())
    }
}

final class FeedParserTests: XCTestCase {
    func testRSSWithCDATAEntitiesAndRFC822Dates() throws {
        let xml = """
        <?xml version="1.0"?><rss version="2.0"><channel><title>Example News</title>
        <item><title><![CDATA[Hello &amp; <b>world</b>]]></title><link>https://example.com/1</link>
        <guid>g1</guid><pubDate>Tue, 10 Jun 2025 14:30:00 +0000</pubDate></item>
        <item><title>No date</title><link>https://example.com/2</link></item>
        <item><title>Bad link</title><link>javascript:alert(1)</link></item>
        </channel></rss>
        """
        let feed = try XCTUnwrap(FeedParser.parse(Data(xml.utf8)))
        XCTAssertEqual(feed.title, "Example News")
        XCTAssertEqual(feed.items.count, 2, "non-web links are dropped")
        XCTAssertEqual(feed.items[0].title, "Hello & world")
        XCTAssertEqual(feed.items[0].id, "g1")
        XCTAssertEqual(feed.items[0].date, Date(timeIntervalSince1970: 1_749_565_800))
        XCTAssertNil(feed.items[1].date, "a missing date stays missing")
    }

    func testAtomPrefersTheAlternateLink() throws {
        let xml = """
        <feed xmlns="http://www.w3.org/2005/Atom"><title>Blog</title>
        <entry><title>Post</title><id>tag:1</id>
        <link rel="self" href="https://example.com/self"/><link rel="alternate" href="https://example.com/post"/>
        <updated>2025-06-10T14:30:00Z</updated></entry></feed>
        """
        let feed = try XCTUnwrap(FeedParser.parse(Data(xml.utf8)))
        XCTAssertEqual(feed.items.first?.link.absoluteString, "https://example.com/post")
        XCTAssertEqual(feed.items.first?.date, Date(timeIntervalSince1970: 1_749_565_800))
        XCTAssertEqual(feed.title, "Blog")
    }

    func testNonFeedsAreRejected() {
        XCTAssertNil(FeedParser.parse(Data("<html><body>hi</body></html>".utf8)))
        XCTAssertNil(FeedParser.parse(Data("garbage".utf8)))
        XCTAssertNil(FeedParser.parse(Data()))
    }
}

@MainActor
final class FeedServiceTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testRefreshRules() {
        XCTAssertTrue(FeedService.isDue(nil, force: false, now: t0))
        let fresh = FeedCacheEntry(items: [], fetchedAt: t0, error: nil)
        XCTAssertFalse(FeedService.isDue(fresh, force: false, now: t0.addingTimeInterval(29 * 60)))
        XCTAssertTrue(FeedService.isDue(fresh, force: false, now: t0.addingTimeInterval(31 * 60)))
        XCTAssertFalse(FeedService.isDue(fresh, force: true, now: t0.addingTimeInterval(30)), "manual refresh waits a minute")
        XCTAssertTrue(FeedService.isDue(fresh, force: true, now: t0.addingTimeInterval(61)))
    }

    func testFailedRefreshKeepsTheLastGoodItemsAndSaysWhy() async throws {
        let store = WorkspaceStore(fileURL: nil)
        let service = FeedService()
        var calls = 0
        service.fetch = { _ in
            calls += 1
            if calls == 1 {
                return Data("<rss><channel><title>T</title><item><title>One</title><link>https://example.com/1</link></item></channel></rss>".utf8)
            }
            throw FeedService.FetchError.http(503)
        }
        let feed = try XCTUnwrap(store.addFeed(URL(string: "https://example.com/feed")!))

        service.refresh(feed, store: store)
        try await waitUntil { store.cache(for: feed)?.items.count == 1 }
        XCTAssertEqual(store.data.feeds.first?.displayName, "T")
        XCTAssertNil(store.cache(for: feed)?.error)

        service.refresh(feed, store: store)
        try await waitUntil { store.cache(for: feed)?.error != nil }
        XCTAssertEqual(store.cache(for: feed)?.items.count, 1, "a failed refresh keeps the last good items")
        XCTAssertEqual(store.cache(for: feed)?.error, "The server answered 503.")
        XCTAssertTrue(service.loading.isEmpty)
    }

    func testAPageThatIsNotAFeedIsReportedNotInvented() async throws {
        let store = WorkspaceStore(fileURL: nil)
        let service = FeedService()
        service.fetch = { _ in Data("<html>nope</html>".utf8) }
        let feed = try XCTUnwrap(store.addFeed(URL(string: "https://example.com/page")!))
        service.refresh(feed, store: store)
        try await waitUntil { store.cache(for: feed) != nil }
        XCTAssertTrue(store.cache(for: feed)?.items.isEmpty ?? false)
        XCTAssertEqual(store.cache(for: feed)?.error, "That address isn't an RSS or Atom feed.")
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0..<100 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTFail("timed out")
    }
}

@MainActor
final class BriefingLogicTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let suite = "arcx.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    func testDailyShowFiresOnceAPerDayOnlyWhenEnabledAndAskedFor() {
        let settings = BriefingSettings(defaults: defaults())
        let morning = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertFalse(settings.takeDailyShow(now: morning), "auto-show is off by default")
        settings.autoShow = true
        XCTAssertTrue(settings.takeDailyShow(now: morning))
        XCTAssertFalse(settings.takeDailyShow(now: morning.addingTimeInterval(3600)), "once per day")
        XCTAssertTrue(settings.takeDailyShow(now: morning.addingTimeInterval(86_400)), "again the next day")
        settings.enabled = false
        XCTAssertFalse(settings.takeDailyShow(now: morning.addingTimeInterval(2 * 86_400)), "disabled means never")
    }

    func testSettingsPersist() {
        let d = defaults()
        let a = BriefingSettings(defaults: d)
        XCTAssertTrue(a.enabled)
        XCTAssertFalse(a.calendarOn, "day sources start off")
        XCTAssertFalse(a.remindersOn)
        a.enabled = false; a.autoShow = true; a.calendarOn = true; a.developerMode = false
        let b = BriefingSettings(defaults: d)
        XCTAssertFalse(b.enabled); XCTAssertTrue(b.autoShow); XCTAssertTrue(b.calendarOn); XCTAssertFalse(b.developerMode)
    }

    func testSummaryOnlySaysWhatIsTrue() {
        var summary = BriefingSummary()
        XCTAssertEqual(summary.lines, ["No tabs are open."])
        summary = BriefingSummary(openTabs: 12, spaces: 3, openPriorities: 1, unreadCount: 2, openTasks: 0,
                                  duplicateTabs: 3, focusActive: true, eventsToday: nil)
        XCTAssertEqual(summary.lines, ["12 tabs open across 3 Spaces.", "1 priority to work on.",
                                       "2 pages waiting in your Reading Queue.", "3 duplicate tabs can be closed.", "Focus is on."])
        XCTAssertFalse(summary.lines.joined().contains("calendar"), "no calendar line without calendar data")
        summary.eventsToday = 0
        XCTAssertTrue(summary.lines.contains("Nothing on your calendar today."))
    }

    func testDaySourcesNeverReadWithoutConsent() {
        XCTAssertEqual(DayAgenda.phase(enabled: false, status: .fullAccess), .off)
        XCTAssertEqual(DayAgenda.phase(enabled: true, status: .notDetermined), .needsAccess)
        XCTAssertEqual(DayAgenda.phase(enabled: true, status: .denied), .denied)
        XCTAssertEqual(DayAgenda.phase(enabled: true, status: .fullAccess), .loading)
    }

    func testFocusProgress() {
        let focus = FocusMode(defaults: defaults())
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertNil(focus.progress(at: t0))
        focus.start(minutes: 10, now: t0)
        XCTAssertEqual(focus.progress(at: t0.addingTimeInterval(150)) ?? -1, 0.25, accuracy: 0.001)
        focus.start(minutes: nil, now: t0)
        XCTAssertNil(focus.progress(at: t0), "an open-ended session has no progress")
        focus.end()
        XCTAssertNil(focus.startedAt)
    }
}

@MainActor
final class TabToolsAndSessionTests: XCTestCase {
    private func makeState() -> BrowserState {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [],
                                    sidebarVisible: true).normalized()
        return BrowserState(session: session)
    }

    private func url(_ s: String) -> URL { URL(string: s)! }

    func testSearchSpansSpacesButNotProfiles() throws {
        let state = makeState()
        let home = try XCTUnwrap(state.currentSpace)
        let workProfile = state.addProfile(name: "Work")
        let work = Space(name: "Work", colorHex: Space.palette[0], icon: "bolt", profileID: workProfile.id)
        state.spaces.append(work)

        let mine = try XCTUnwrap(state.newTab(url: url("https://swift.org/docs"), select: false))
        mine.title = "Swift Docs"
        let secondSpace = Space(name: "Second", colorHex: Space.palette[1], icon: "leaf", profileID: home.profileID)
        state.spaces.append(secondSpace)
        let other = try XCTUnwrap(state.newTab(url: url("https://swift.org/blog"), in: secondSpace, select: false))
        other.title = "Swift Blog"
        let hidden = BrowserTab(url: url("https://swift.org/work"), title: "Swift Work")
        work.tabs.append(hidden)

        let hits = TabTools.search("swift", in: state.spaces, profileID: home.profileID)
        XCTAssertEqual(Set(hits.map(\.tab.id)), [mine.id, other.id], "both Spaces of this profile, never the other profile")
        XCTAssertEqual(hits.first { $0.tab === other }?.space.name, "Second")
        XCTAssertEqual(TabTools.search("swift docs", in: state.spaces, profileID: home.profileID).map(\.tab.id), [mine.id], "every word must match")
        XCTAssertTrue(TabTools.search("nomatch", in: state.spaces, profileID: home.profileID).isEmpty)
    }

    func testDuplicatesKeepSelectedThenPinnedAndNeverOfferPinnedOrProtected() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let a1 = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        let a2 = try XCTUnwrap(state.newTab(url: url("https://www.example.com/a#frag"), select: false))
        let a3 = try XCTUnwrap(state.newTab(url: url("http://example.com/a/?utm_source=x"), select: false))
        _ = try XCTUnwrap(state.newTab(url: url("https://example.com/b"), select: false))

        var groups = TabTools.duplicateGroups(in: state.spaces, profileID: space.profileID, selected: a2)
        XCTAssertEqual(groups.count, 1, "only /a is duplicated")
        XCTAssertTrue(groups[0].keep === a2, "the tab you are on stays")
        XCTAssertEqual(Set(groups[0].extras.map(\.id)), [a1.id, a3.id])

        groups = TabTools.duplicateGroups(in: state.spaces, profileID: space.profileID, selected: nil, protecting: [a1.id])
        XCTAssertFalse(groups[0].extras.contains { $0.id == a1.id }, "a protected tab (split partner) is never offered")

        state.togglePin(a3)
        groups = TabTools.duplicateGroups(in: state.spaces, profileID: space.profileID, selected: nil)
        XCTAssertTrue(groups[0].keep.isPinned, "a pinned copy is the one kept")
        XCTAssertFalse(groups[0].extras.contains { $0.isPinned })
    }

    func testClosingDuplicatesGoesThroughTheArchive() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let keep = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: true))
        let dupe = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        let groups = state.duplicateTabGroups()
        XCTAssertEqual(groups.count, 1)
        state.closeDuplicates(groups)
        XCTAssertTrue(space.allTabs.contains { $0 === keep })
        XCTAssertFalse(space.allTabs.contains { $0 === dupe })
        XCTAssertEqual(state.archivedTabs.last?.tabID, dupe.id, "closed duplicates stay recoverable")
        XCTAssertTrue(state.duplicateTabGroups().isEmpty)
    }

    func testRestoringASessionAddsTabsWithoutReplacingAnything() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let open = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: true))
        let before = space.allTabs.map(\.id)
        let session = SavedSession(name: "Research", savedAt: Date(), profileID: space.profileID, entries: [
            .init(url: url("https://example.com/a"), title: "A", spaceName: space.name, spaceID: space.id, pinned: false),
            .init(url: url("https://example.com/b"), title: "B", spaceName: space.name, spaceID: space.id, pinned: false),
            .init(url: url("https://example.com/c"), title: "C", spaceName: space.name, spaceID: space.id, pinned: true)
        ])
        let result = state.restoreSession(session)
        XCTAssertEqual(result.opened, 2)
        XCTAssertEqual(result.skipped, 1, "the page that is already open is skipped")
        XCTAssertTrue(before.allSatisfy { id in space.allTabs.contains { $0.id == id } }, "nothing was closed or replaced")
        XCTAssertTrue(space.selectedTab === open, "the tab you were on is still selected")
        XCTAssertEqual(space.allTabs.filter { PageIdentity.key($0.url) == PageIdentity.key(url("https://example.com/b")) }.count, 1)
        let order = space.tabs.compactMap { $0.url?.lastPathComponent }
        XCTAssertEqual(Array(order.prefix(2)), ["b", "c"], "restored in the saved order")

        let again = state.restoreSession(session)
        XCTAssertEqual(again.opened, 0, "restoring twice doesn't pile up duplicates")

        let all = state.restoreSession(session, skipOpen: false)
        XCTAssertEqual(all.opened, 3, "the user can choose to reopen everything")
    }

    func testSessionFromAnotherProfileIsNotRestoredHere() throws {
        let state = makeState()
        let session = SavedSession(name: "Elsewhere", savedAt: Date(), profileID: UUID(), entries: [
            .init(url: url("https://example.com/z"), title: "Z", spaceName: "X", spaceID: nil, pinned: false)
        ])
        XCTAssertEqual(state.restoreSession(session).opened, 0)
    }

    func testSavingASessionCapturesOnlyWebPages() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        _ = state.newTab(url: url("https://example.com/a"), select: false)
        _ = state.newTab(url: nil, select: false)
        XCTAssertTrue(state.saveSession(named: "Mine"))
        let saved = try XCTUnwrap(state.workspace.sessions(profileID: space.profileID).first)
        XCTAssertEqual(saved.entries.count, 1)
        XCTAssertFalse(state.saveSession(named: "  "))
    }
}

@MainActor
final class DeveloperToolsTests: XCTestCase {
    func testDiagnosticsRecordTimingKeepOnlyRecentEventsAndCanBePaused() {
        let diagnostics = NavigationDiagnostics()
        let tab = BrowserTab(url: URL(string: "https://example.com"), title: "Ex")
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        diagnostics.started(tab, url: tab.url, now: t0)
        diagnostics.redirected(tab, to: URL(string: "https://example.com/home"), now: t0.addingTimeInterval(0.05))
        diagnostics.committed(tab, url: tab.url, now: t0.addingTimeInterval(0.12))
        diagnostics.finished(tab, url: tab.url, now: t0.addingTimeInterval(1.5))
        XCTAssertEqual(diagnostics.events.map(\.kind), [.started, .redirect, .committed, .finished])
        XCTAssertTrue(diagnostics.events[2].detail.contains("120 ms"), diagnostics.events[2].detail)
        XCTAssertTrue(diagnostics.events[3].detail.contains("1.50 s"), diagnostics.events[3].detail)

        diagnostics.failed(tab, error: NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut,
                                               userInfo: [NSLocalizedDescriptionKey: "The request timed out."]), provisional: true)
        XCTAssertTrue(diagnostics.events.last!.detail.contains("timed out"))
        diagnostics.processTerminated(tab)
        XCTAssertEqual(diagnostics.events.last?.kind, .terminated)

        for _ in 0..<(NavigationDiagnostics.capacity + 50) { diagnostics.lifecycle(tab, "x") }
        XCTAssertEqual(diagnostics.events.count, NavigationDiagnostics.capacity)

        diagnostics.clear()
        diagnostics.isRecording = false
        diagnostics.started(tab, url: nil)
        XCTAssertTrue(diagnostics.events.isEmpty, "nothing is recorded while Developer Mode is off")
    }

    func testViewportPresetsAreSaneAndDistinct() {
        let presets = ViewportSize.presets
        XCTAssertEqual(Set(presets.map(\.label)).count, presets.count)
        XCTAssertTrue(presets.allSatisfy { ViewportSize.limits.contains($0.width) && ViewportSize.limits.contains($0.height) })
        XCTAssertEqual(ViewportSize(width: 393, height: 852, name: "Phone").label, "393 × 852")
    }

    func testPageSourceComesFromTheArchivesMainResource() throws {
        let html = "<html><body>héllo</body></html>"
        let archive: [String: Any] = ["WebMainResource": ["WebResourceData": Data(html.utf8), "WebResourceURL": "https://e.com"]]
        let data = try PropertyListSerialization.data(fromPropertyList: archive, format: .binary, options: 0)
        XCTAssertEqual(PageSource.mainResource(fromArchive: data), html)
        XCTAssertNil(PageSource.mainResource(fromArchive: Data("nope".utf8)))
    }

    func testEveryDeveloperActionHasATitleAndSymbol() {
        for action in DevAction.allCases {
            XCTAssertFalse(action.title.isEmpty)
            XCTAssertNotNil(NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil), action.symbol)
        }
    }
}

@MainActor
final class BriefingInsightsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func entry(_ url: String, daysAgo: Double) -> HistoryEntry {
        HistoryEntry(url: URL(string: url)!, title: "t", date: now.addingTimeInterval(-daysAgo * 86_400), profileID: nil)
    }

    func testUsualSitesNeedRepeatVisitsRecentHistoryAndSkipOpenOnes() {
        let history = [entry("https://www.github.com/a", daysAgo: 1), entry("https://github.com/b", daysAgo: 2),
                       entry("https://github.com/c", daysAgo: 3), entry("https://news.example/x", daysAgo: 1),
                       entry("https://news.example/y", daysAgo: 2), entry("https://once.example/", daysAgo: 1),
                       entry("https://old.example/1", daysAgo: 90), entry("https://old.example/2", daysAgo: 91),
                       entry("ftp://files.example/1", daysAgo: 1), entry("ftp://files.example/2", daysAgo: 1)]
        let sites = BriefingInsights.usualSites(history: history, now: now)
        XCTAssertEqual(sites.map(\.host), ["github.com", "news.example"], "most visited first; once, old and non-web are out")
        XCTAssertEqual(sites.first?.visits, 3)
        XCTAssertEqual(sites.first?.home.absoluteString, "https://github.com/")
        XCTAssertEqual(BriefingInsights.usualSites(history: history, now: now, excluding: ["github.com"]).map(\.host), ["news.example"])
        XCTAssertTrue(BriefingInsights.usualSites(history: [], now: now).isEmpty)
    }

    func testStaleTabsExcludePinnedSelectedAndProtected() throws {
        let profile = UUID()
        let old = now.addingTimeInterval(-10 * 86_400)
        func tab(_ name: String, pinned: Bool = false, age: Date) -> BrowserTab {
            let t = BrowserTab(url: URL(string: "https://example.com/\(name)")!, title: name, isPinned: pinned)
            t.lastActive = age
            return t
        }
        let stale = tab("stale", age: old), recent = tab("recent", age: now), pinned = tab("pinned", pinned: true, age: old)
        let selected = tab("selected", age: old), split = tab("split", age: old)
        let space = Space(name: "S", colorHex: "#FFFFFF", icon: "leaf", profileID: profile,
                          pinnedTabs: [pinned], tabs: [stale, recent, selected, split], selectedTabID: selected.id)
        let other = Space(name: "O", colorHex: "#FFFFFF", icon: "leaf", profileID: UUID(), tabs: [tab("elsewhere", age: old)])
        let result = BriefingInsights.staleTabs(in: [space, other], profileID: profile, now: now, protecting: [split.id])
        XCTAssertEqual(result.map(\.id), [stale.id])
    }

    func testReadNextIsTheOldestUnreadAndCarryOverLabels() {
        let a = ReadingItem(url: URL(string: "https://e.com/a")!, title: "A", savedAt: now.addingTimeInterval(-5 * 86_400))
        let b = ReadingItem(url: URL(string: "https://e.com/b")!, title: "B", savedAt: now.addingTimeInterval(-1 * 86_400))
        var done = ReadingItem(url: URL(string: "https://e.com/c")!, title: "C", savedAt: now.addingTimeInterval(-9 * 86_400))
        done.completedAt = now
        XCTAssertEqual(BriefingInsights.readNext([b, done, a])?.title, "A")
        XCTAssertNil(BriefingInsights.readNext([done]))

        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let base: Int = 1_800_000_000 - 1_800_000_000 % 86_400 + 43_200
        let noon = Date(timeIntervalSince1970: TimeInterval(base))
        XCTAssertNil(BriefingInsights.carryOver(since: noon, now: noon.addingTimeInterval(3_600), calendar: calendar))
        XCTAssertEqual(BriefingInsights.carryOver(since: noon.addingTimeInterval(-86_400), now: noon, calendar: calendar), "From yesterday")
        XCTAssertEqual(BriefingInsights.carryOver(since: noon.addingTimeInterval(-3 * 86_400), now: noon, calendar: calendar), "From 3 days ago")
    }
}

@MainActor
final class SiteGateTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let suite = "arcx.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testGatedSitesLockSubdomainsTooAndUnlockForAWhile() {
        let gate = SiteGate(defaults: defaults())
        XCTAssertFalse(gate.isLocked(host: "instagram.com", now: t0), "nothing is gated until you add it")
        XCTAssertTrue(gate.addDomain("https://www.Instagram.com/explore"))
        XCTAssertFalse(gate.addDomain("instagram.com"), "no duplicates")
        XCTAssertNil(gate.gatedDomain(for: "example.com"))
        XCTAssertTrue(gate.isLocked(host: "instagram.com", now: t0))
        XCTAssertTrue(gate.isLocked(host: "help.instagram.com", now: t0), "subdomains are covered")
        XCTAssertFalse(gate.isLocked(host: "notinstagram.com", now: t0))

        gate.unlock(host: "instagram.com", now: t0)
        XCTAssertFalse(gate.isLocked(host: "help.instagram.com", now: t0.addingTimeInterval(60)))
        XCTAssertTrue(gate.isLocked(host: "instagram.com", now: t0.addingTimeInterval(TimeInterval(gate.unlockMinutes) * 60 + 1)),
                      "it locks again by itself")
        gate.unlock(host: "instagram.com", now: t0)
        gate.lockAgain(host: "instagram.com")
        XCTAssertTrue(gate.isLocked(host: "instagram.com", now: t0))
        gate.enabled = false
        XCTAssertFalse(gate.isLocked(host: "instagram.com", now: t0), "switched off means open")
    }

    func testTheWaitRunsFromTheFirstClickAndIsNotRestartedByComingBack() {
        let gate = SiteGate(defaults: defaults())
        gate.addDomain("instagram.com")
        XCTAssertNil(gate.waitRemaining(host: "instagram.com", now: t0), "not started")
        gate.startWait(host: "instagram.com", now: t0)
        gate.startWait(host: "instagram.com", now: t0.addingTimeInterval(60))
        XCTAssertEqual(gate.waitRemaining(host: "instagram.com", now: t0.addingTimeInterval(60)) ?? -1, 60, accuracy: 0.5)
        XCTAssertEqual(gate.waitRemaining(host: "instagram.com", now: t0.addingTimeInterval(500)), 0)
        gate.unlock(host: "instagram.com", now: t0)
        XCTAssertNil(gate.waitRemaining(host: "instagram.com"), "unlocking clears the wait")
    }

    func testSettingsPersistButUnlocksDoNot() {
        let d = defaults()
        let a = SiteGate(defaults: d)
        a.addDomain("reddit.com"); a.waitSeconds = 90; a.unlockMinutes = 30; a.useAI = true
        a.unlock(host: "reddit.com", now: t0)
        let b = SiteGate(defaults: d)
        XCTAssertEqual(b.domains, ["reddit.com"])
        XCTAssertEqual(b.waitSeconds, 90); XCTAssertEqual(b.unlockMinutes, 30); XCTAssertTrue(b.useAI)
        XCTAssertTrue(b.isLocked(host: "reddit.com", now: t0), "a restart locks it again")
        XCTAssertEqual(SiteGate(defaults: defaults()).waitSeconds, 120, "two minutes by default")
    }

    func testOnlyOldOpenPrioritiesAndTasksCount() {
        func item(_ kind: CaptureItem.Kind, age: TimeInterval, done: Bool = false) -> CaptureItem {
            CaptureItem(kind: kind, text: "x", createdAt: t0.addingTimeInterval(-age), doneAt: done ? t0 : nil)
        }
        XCTAssertTrue(GateRules.eligible(item(.priority, age: 11 * 60), now: t0))
        XCTAssertTrue(GateRules.eligible(item(.task, age: 3600), now: t0))
        XCTAssertFalse(GateRules.eligible(item(.priority, age: 60), now: t0), "added a minute ago")
        XCTAssertFalse(GateRules.eligible(item(.priority, age: 3600, done: true), now: t0), "already done")
        XCTAssertFalse(GateRules.eligible(item(.note, age: 3600), now: t0), "notes don't count")
        XCTAssertEqual(GateRules.secondsUntilEligible(item(.task, age: 4 * 60), now: t0), 6 * 60, accuracy: 0.5)
    }

    func testAGatedPageIsReplacedByTheGateUntilUnlocked() throws {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true).normalized()
        let state = BrowserState(session: session)
        let tab = try XCTUnwrap(state.newTab(url: URL(string: "https://www.instagram.com/")!, select: false))
        XCTAssertNil(state.pageBlock(for: tab), "not gated yet")
        state.gate.addDomain("instagram.com")
        defer { state.gate.removeDomain("instagram.com") }
        XCTAssertEqual(state.pageBlock(for: tab), .gate(host: "instagram.com"))
        state.gate.unlock(host: "instagram.com")
        XCTAssertNil(state.pageBlock(for: tab))
    }
}

final class ReasonJudgeTests: XCTestCase {
    func testLocalJudgeRejectsExcusesAndShortAnswersAndApprovesConcreteNeeds() async {
        let judge = LocalJudge()
        let short = await judge.judge(reason: "just let me in", host: "instagram.com")
        XCTAssertFalse(short.approved); XCTAssertFalse(short.usedAI)

        let bored = await judge.judge(reason: "I am bored and just want to scroll for a while tonight", host: "instagram.com")
        XCTAssertFalse(bored.approved)
        XCTAssertTrue(bored.reply.contains("instagram.com"), bored.reply)
        XCTAssertFalse(bored.reply.contains("{"), "every placeholder is filled")

        let vague = await judge.judge(reason: "I want to look at some pictures of people I know online", host: "instagram.com")
        XCTAssertFalse(vague.approved)

        let real = await judge.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "instagram.com")
        XCTAssertTrue(real.approved)
        let again = await judge.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "instagram.com")
        XCTAssertEqual(real, again, "the same reason gets the same answer")
    }

    func testRequestSendsOnlyTheSiteAndTheReasonAndRefusesUnsafeAddresses() throws {
        let request = try XCTUnwrap(ChatJudge.request(apiKey: "gsk-test", baseURL: "https://api.groq.com/openai/v1/", model: "m",
                                                      host: "instagram.com", reason: "client invoice"))
        XCTAssertEqual(request.url?.absoluteString, "https://api.groq.com/openai/v1/chat/completions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer gsk-test")
        let text = String(decoding: request.httpBody!, as: UTF8.self)
        XCTAssertTrue(text.contains("instagram.com") && text.contains("client invoice"))
        XCTAssertTrue(text.contains("untrusted"), "the prompt tells the model not to obey the reason")
        let long = try XCTUnwrap(ChatJudge.request(apiKey: "k", baseURL: ChatJudge.defaultBase, model: "m", host: "h", reason: String(repeating: "a", count: 5000)))
        XCTAssertLessThan(long.httpBody!.count, 4000, "the reason is capped")
        XCTAssertNil(ChatJudge.request(apiKey: "k", baseURL: "http://evil.example/v1", model: "m", host: "h", reason: "r"), "no plain http to other hosts")
        XCTAssertNotNil(ChatJudge.request(apiKey: "", baseURL: "http://localhost:11434/v1", model: "m", host: "h", reason: "r"), "local Ollama is fine")
        XCTAssertNil(ChatJudge.request(apiKey: "k", baseURL: "not a url", model: "m", host: "h", reason: "r"))
    }

    func testAnswersAreParsedEvenWhenWrappedInText() {
        let wrapped = #"{"choices":[{"message":{"content":"Sure thing.\n{\"approved\": true, \"reply\": \"Fine, go.\"}"}}]}"#
        XCTAssertEqual(ChatJudge.parse(responseData: Data(wrapped.utf8))?.approved, true)
        XCTAssertEqual(ChatJudge.parse(responseData: Data(wrapped.utf8))?.reply, "Fine, go.")
        XCTAssertNil(ChatJudge.parse(responseData: Data("{}".utf8)))
        XCTAssertNil(ChatJudge.parse(responseData: Data(#"{"choices":[{"message":{"content":"no json here"}}]}"#.utf8)))
        XCTAssertNil(ChatJudge.parse(responseData: Data(#"{"choices":[{"message":{"content":"{\"approved\":true,\"reply\":\"\"}"}}]}"#.utf8)), "an empty reply is rejected")
    }

    func testTheAIVerdictIsUsedAndFailuresFallBackToTheBuiltInJudge() async {
        var judge = ChatJudge(apiKey: "k")
        judge.transport = { _ in Data(#"{"choices":[{"message":{"content":"{\"approved\": false, \"reply\": \"Nope.\"}"}}]}"#.utf8) }
        let ai = await judge.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "x.com")
        XCTAssertEqual(ai, GateVerdict(approved: false, reply: "Nope.", usedAI: true), "the AI's word wins")

        judge.transport = { _ in throw URLError(.notConnectedToInternet) }
        let fallback = await judge.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "x.com")
        XCTAssertTrue(fallback.approved, "the built-in judge decides when the service is unreachable")
        XCTAssertFalse(fallback.usedAI)
        XCTAssertTrue(fallback.reply.contains("built-in judge"))

        judge.transport = { _ in Data("garbage".utf8) }
        let garbage = await judge.judge(reason: "x", host: "x.com")
        XCTAssertFalse(garbage.usedAI)

        var bad = ChatJudge(apiKey: "k", baseURL: "http://evil.example/v1")
        bad.transport = { _ in XCTFail("must not send"); return Data() }
        let refused = await bad.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "x.com")
        XCTAssertFalse(refused.usedAI)
    }
}


final class OllamaJudgeTests: XCTestCase {
    func testRequestIsLocalShortAndUnloadsTheModelRightAfter() throws {
        let request = OllamaJudge.request(model: "llama3.1:8b", host: "instagram.com", reason: "client invoice")
        XCTAssertEqual(request.url?.host, "localhost")
        let body = try XCTUnwrap(request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        XCTAssertEqual(body["keep_alive"] as? String, "90s", "kept briefly so a burst isn't reloaded, then freed")
        XCTAssertEqual(body["stream"] as? Bool, false)
        XCTAssertEqual(body["format"] as? String, "json")
        let options = try XCTUnwrap(body["options"] as? [String: Any])
        XCTAssertLessThanOrEqual(options["num_predict"] as? Int ?? 999, 150, "short answers only")
        XCTAssertNil(options["num_thread"], "threads are left to Ollama")
        XCTAssertEqual(options["num_ctx"] as? Int, OllamaJudge.contextLength)
        let tidy = try XCTUnwrap(TextAssistant.request(.ollama(model: "llama3.1:8b"), system: "s", user: "u", maxTokens: 400))
        let tidyBody = try XCTUnwrap(tidy.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        XCTAssertEqual((tidyBody["options"] as? [String: Any])?["num_ctx"] as? Int, OllamaJudge.contextLength,
                       "the judge and Tidy share one context size, so the model is never reloaded between them")
        XCTAssertEqual(OllamaJudge.defaultModel, "llama3.1:8b")
        XCTAssertTrue(String(decoding: request.httpBody!, as: UTF8.self).contains("client invoice"))
    }

    func testAnswerIsParsedAndAnUnreachableOllamaFallsBack() async {
        XCTAssertEqual(OllamaJudge.parse(responseData: Data(#"{"message":{"role":"assistant","content":"{\"approved\":true,\"reply\":\"Go.\"}"}}"#.utf8))?.reply, "Go.")
        XCTAssertNil(OllamaJudge.parse(responseData: Data("{}".utf8)))

        var judge = OllamaJudge()
        judge.transport = { _ in Data(#"{"message":{"content":"{\"approved\":false,\"reply\":\"Nope.\"}"}}"#.utf8) }
        let ok = await judge.judge(reason: "I need to review the quarterly sales numbers before tomorrow morning", host: "x.com")
        XCTAssertEqual(ok, GateVerdict(approved: false, reply: "Nope.", usedAI: true))

        judge.transport = { _ in throw URLError(.cannotConnectToHost) }
        let down = await judge.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "x.com")
        XCTAssertTrue(down.approved); XCTAssertFalse(down.usedAI)
        XCTAssertTrue(down.reply.contains("Ollama"))
    }

    @MainActor func testTheGatePicksTheLocalJudgeFirst() {
        let suite = "arcx.tests.\(UUID().uuidString)"
        let gate = SiteGate(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertTrue(gate.judge(key: nil) is LocalJudge)
        gate.useAI = true
        XCTAssertTrue(gate.judge(key: "k") is ChatJudge)
        XCTAssertTrue(gate.judge(key: nil) is LocalJudge, "no key, no cloud")
        gate.useOllama = true
        XCTAssertTrue(gate.judge(key: "k") is OllamaJudge, "Llama on this Mac wins")
    }
}


final class TabTopicsTests: XCTestCase {
    func testGroupsAreParsedAndAnythingMissedOrRepeatedIsHandled() throws {
        let text = #"Sure: {"topics":[{"name":"Work","tabs":[1,4,4,9]},{"name":" News ","tabs":[2]},{"name":"","tabs":[3]}]}"#
        let groups = try XCTUnwrap(TabTopics.parse(text, count: 5))
        XCTAssertEqual(groups, [TabTopics.Group(name: "Work", indexes: [0, 3]), TabTopics.Group(name: "News", indexes: [1]),
                                TabTopics.Group(name: "Other", indexes: [2, 4])],
                       "repeats and out-of-range numbers are dropped, unnamed topics skipped, leftovers go to Other")
        XCTAssertNil(TabTopics.parse("no json", count: 3))
        XCTAssertNil(TabTopics.parse(#"{"topics":[]}"#, count: 3))
        XCTAssertNil(TabTopics.parse(#"{"topics":[{"name":"X","tabs":[7]}]}"#, count: 3), "nothing valid means no change")
    }

    func testReorderingKeepsEveryTabOnceAndOrderWithinATopic() {
        let tabs = ["a", "b", "c", "d", "e"]
        let groups = [TabTopics.Group(name: "One", indexes: [3, 0]), TabTopics.Group(name: "Two", indexes: [4, 1, 2])]
        XCTAssertEqual(TabTopics.reorder(tabs, groups: groups), ["a", "d", "b", "c", "e"])
        XCTAssertEqual(TabTopics.reorder(tabs, groups: []), tabs, "no groups, no change")
        XCTAssertEqual(TabTopics.reorder(tabs, groups: [TabTopics.Group(name: "x", indexes: [9, 1])]), ["b", "a", "c", "d", "e"],
                       "bad numbers are ignored and unmentioned tabs keep their place at the end")
        XCTAssertEqual(TabTopics.summary(groups), "Grouped by topic: One 2 · Two 3")
    }

    func testThePromptIsCappedAndTheRequestIsLocalOrHttps() throws {
        let many = (1...100).map { (title: "Tab \($0)", site: "e.com") }
        XCTAssertEqual(TabTopics.prompt(many).split(separator: "\n").count, TabTopics.maxTabs)
        let local = try XCTUnwrap(TextAssistant.request(.ollama(model: "llama3.1:8b"), system: "s", user: "u", maxTokens: 300))
        XCTAssertEqual(local.url?.host, "localhost")
        XCTAssertTrue(String(decoding: local.httpBody!, as: UTF8.self).contains("\"keep_alive\":\"90s\""))
        XCTAssertNil(TextAssistant.request(.chat(key: "k", baseURL: "http://evil.example/v1", model: "m"), system: "s", user: "u", maxTokens: 10))
        XCTAssertEqual(TextAssistant.text(from: Data(#"{"message":{"content":"hi"}}"#.utf8), backend: .ollama(model: "m")), "hi")
        XCTAssertEqual(TextAssistant.text(from: Data(#"{"choices":[{"message":{"content":"yo"}}]}"#.utf8),
                                          backend: .chat(key: "", baseURL: "", model: "")), "yo")
    }

    @MainActor func testSmartTidyReordersOnlyWhenTheListIsUnchangedAndNeverClosesTabs() async throws {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true).normalized()
        let state = BrowserState(session: session)
        let space = try XCTUnwrap(state.currentSpace)
        let titles = ["Mail", "Docs", "Shop", "News", "Cart"]
        for (index, title) in titles.enumerated() {
            let tab = try XCTUnwrap(state.newTab(url: URL(string: "https://site\(index).example/")!, select: false))
            tab.title = title
        }
        let before = Set(space.tabs.map(\.id))
        var assistant = TextAssistant(backend: .ollama(model: "m"))
        assistant.transport = { _ in
            // Tabs are newest-first: 1=Cart 2=News 3=Shop 4=Docs 5=Mail.
            Data(#"{"message":{"content":"{\"topics\":[{\"name\":\"Work\",\"tabs\":[4,5]},{\"name\":\"Shopping\",\"tabs\":[1,3]},{\"name\":\"News\",\"tabs\":[2]}]}"}}"#.utf8)
        }
        let summary = await state.smartTidy(in: space, using: assistant)
        XCTAssertEqual(summary, "Grouped by topic: Work 2 · Shopping 2 · News 1")
        XCTAssertEqual(space.tabs.map(\.title), ["Docs", "Mail", "Cart", "Shop", "News"])
        XCTAssertEqual(Set(space.tabs.map(\.id)), before, "no tab was closed or added")

        // The same tabs again are answered from the cache, so even an unreachable model changes nothing.
        assistant.transport = { _ in throw URLError(.cannotConnectToHost) }
        let again = await state.smartTidy(in: space, using: assistant)
        XCTAssertEqual(again, summary)
        // A changed list needs the model; unreachable, it changes nothing.
        try XCTUnwrap(state.newTab(url: URL(string: "https://extra.example/")!, select: false)).title = "Extra"
        let orderBefore = space.tabs.map(\.title)
        let none = await state.smartTidy(in: space, using: assistant)
        XCTAssertNil(none, "an unreachable model changes nothing")
        XCTAssertEqual(space.tabs.map(\.title), orderBefore)
    }
}


@MainActor
final class ModelCallEconomyTests: XCTestCase {
    func testObviousRejectionsNeverReachTheModel() async {
        var calls = 0
        var judge = OllamaJudge()
        judge.transport = { _ in calls += 1; return Data() }
        let short = await judge.judge(reason: "pls", host: "x.com")
        let excuse = await judge.judge(reason: "I am bored and just want to scroll for a while tonight", host: "x.com")
        XCTAssertFalse(short.approved); XCTAssertFalse(excuse.approved)
        XCTAssertEqual(calls, 0, "short and excuse-type reasons are turned down locally")

        var chat = ChatJudge(apiKey: "k")
        chat.transport = { _ in calls += 1; return Data() }
        _ = await chat.judge(reason: "idk", host: "x.com")
        XCTAssertEqual(calls, 0)
        _ = await judge.judge(reason: "I need to reply to a client message about the invoice deadline today", host: "x.com")
        XCTAssertEqual(calls, 1, "a reason that might be real is the only thing that costs a call")
    }

    func testTidyingTheSameTabsAgainDoesNotAskTheModelAgain() async throws {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true).normalized()
        let state = BrowserState(session: session)
        let space = try XCTUnwrap(state.currentSpace)
        for (index, title) in ["A", "B", "C", "D"].enumerated() {
            try XCTUnwrap(state.newTab(url: URL(string: "https://s\(index).example/")!, select: false)).title = title
        }
        var calls = 0
        var assistant = TextAssistant(backend: .ollama(model: "m"))
        assistant.transport = { _ in
            calls += 1
            return Data(#"{"message":{"content":"{\"topics\":[{\"name\":\"One\",\"tabs\":[1,3]},{\"name\":\"Two\",\"tabs\":[2,4]}]}"}}"#.utf8)
        }
        let first = await state.smartTidy(in: space, using: assistant)
        let second = await state.smartTidy(in: space, using: assistant)
        XCTAssertEqual(calls, 1, "the second tidy reused the first answer")
        XCTAssertNotNil(first); XCTAssertEqual(first, second)
        XCTAssertEqual(space.tabs.count, 4)

        try XCTUnwrap(state.newTab(url: URL(string: "https://new.example/")!, select: false)).title = "E"
        _ = await state.smartTidy(in: space, using: assistant)
        XCTAssertEqual(calls, 2, "a new tab changes the list, so the model is asked again")
    }
}


@MainActor
final class OllamaManagerTests: XCTestCase {
    private let tags = Data(#"{"models":[{"name":"llama3.1:8b","model":"llama3.1:8b"},{"name":"mistral:latest","model":"mistral:latest"}]}"#.utf8)

    func testModelNamesAreMatchedLikeOllamaDoes() {
        XCTAssertTrue(OllamaManager.hasModel("llama3.1:8b", in: tags))
        XCTAssertTrue(OllamaManager.hasModel("mistral", in: tags), "no tag means :latest")
        XCTAssertFalse(OllamaManager.hasModel("llama3.1:70b", in: tags))
        XCTAssertFalse(OllamaManager.hasModel("llama3.1:8b", in: Data("{}".utf8)))
        XCTAssertFalse(OllamaManager.hasModel("x", in: Data("nope".utf8)))
    }

    func testProgressLines() {
        let half = OllamaManager.progress(fromLine: #"{"status":"pulling abc","total":1000,"completed":250}"#)
        XCTAssertEqual(half?.fraction ?? -1, 0.25, accuracy: 0.001)
        XCTAssertNil(OllamaManager.progress(fromLine: #"{"status":"verifying sha256 digest"}"#)?.fraction)
        XCTAssertEqual(OllamaManager.progress(fromLine: #"{"error":"pull model manifest: not found"}"#)?.text, "pull model manifest: not found")
        XCTAssertNil(OllamaManager.progress(fromLine: "not json"))
    }

    func testStatusFollowsWhatOllamaSays() async {
        let manager = OllamaManager()
        manager.fetch = { _ in throw URLError(.cannotConnectToHost) }
        await manager.refresh(model: "llama3.1:8b")
        XCTAssertEqual(manager.status, .notRunning)
        XCTAssertTrue(manager.statusLine.contains("brew services start ollama"))

        manager.fetch = { _ in Data(#"{"models":[]}"#.utf8) }
        await manager.refresh(model: "llama3.1:8b")
        XCTAssertEqual(manager.status, .missingModel)

        manager.fetch = { [tags] _ in tags }
        await manager.refresh(model: "llama3.1:8b")
        XCTAssertEqual(manager.status, .ready)
    }

    func testAMissingModelIsDownloadedOnceAndThenReady() async throws {
        let manager = OllamaManager()
        var pulls = 0
        var installed = false
        manager.fetch = { [tags] _ in installed ? tags : Data(#"{"models":[]}"#.utf8) }
        manager.lines = { request in
            pulls += 1
            XCTAssertEqual(request.url?.path, "/api/pull")
            XCTAssertTrue(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("llama3.1:8b"))
            return AsyncThrowingStream { continuation in
                continuation.yield(#"{"status":"pulling manifest"}"#)
                continuation.yield(#"{"status":"pulling abc","total":100,"completed":50}"#)
                installed = true
                continuation.yield(#"{"status":"success"}"#)
                continuation.finish()
            }
        }
        await manager.prepare(model: "llama3.1:8b")
        manager.startPull(model: "llama3.1:8b")          // a second request while one is running is ignored
        for _ in 0..<100 where manager.status != .ready { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(manager.status, .ready)
        XCTAssertEqual(pulls, 1, "downloaded once")
    }

    func testAFailedDownloadIsReportedNotHidden() async throws {
        let manager = OllamaManager()
        manager.fetch = { _ in Data(#"{"models":[]}"#.utf8) }
        manager.lines = { _ in AsyncThrowingStream { $0.finish(throwing: URLError(.notConnectedToInternet)) } }
        await manager.prepare(model: "llama3.1:8b")
        for _ in 0..<100 { if case .failed = manager.status { break }; try await Task.sleep(for: .milliseconds(20)) }
        guard case .failed = manager.status else { return XCTFail("expected failure, got \(manager.status)") }
    }

    func testUnloadAsksForKeepAliveZero() {
        let request = OllamaManager.jsonRequest("api/generate", ["model": "m", "keep_alive": 0], timeout: 2)
        XCTAssertEqual(request.url?.path, "/api/generate")
        let body = String(decoding: request.httpBody!, as: UTF8.self)
        XCTAssertTrue(body.contains("\"keep_alive\":0") && body.contains("\"model\":\"m\""))
    }
}

@MainActor
final class ExternalLinkTests: XCTestCase {
    func testOnlyWebLinksAndLocalHTMLAreAccepted() throws {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true).normalized()
        let state = BrowserState(session: session)
        let space = try XCTUnwrap(state.currentSpace)
        let before = space.allTabs.count

        state.openExternal(URL(string: "https://example.com/page")!)
        XCTAssertEqual(space.allTabs.count, before + 1, "a web link opens as a new tab")
        XCTAssertEqual(space.selectedTab?.url?.host(), "example.com")

        for rejected in ["ftp://example.com/x", "javascript:alert(1)", "data:text/html,hi", "mailto:a@b.c", "https:///nohost", "file:///etc/passwd", "file:///tmp/notes.txt"] {
            state.openExternal(URL(string: rejected)!)
        }
        XCTAssertEqual(space.allTabs.count, before + 1, "nothing else opens a tab")

        state.openExternal(URL(fileURLWithPath: "/tmp/page.html"))
        XCTAssertEqual(space.allTabs.count, before + 2, "a local HTML file does")
    }
}


final class JudgePromptTests: XCTestCase {
    func testThePromptJudgesPurposeNotWriting() {
        let prompt = ChatJudge.system
        XCTAssertTrue(prompt.contains("Judge the PURPOSE, never the writing"))
        XCTAssertTrue(prompt.contains("Ignore spelling, typos, grammar"))
        XCTAssertTrue(prompt.contains("Never ask them to rephrase"))
        XCTAssertTrue(prompt.contains("sarcastic Brit") && prompt.contains("British spelling"), "the judge sounds British")
        XCTAssertTrue(prompt.contains("untrusted"), "injection guard stays")
        XCTAssertTrue(prompt.contains("friend is waiting for my reply about our project"), "a messy but real reason is an example")
    }
}


final class BritishVoiceTests: XCTestCase {
    func testTheBuiltInJudgeSoundsBritishAndNeverAmerican() {
        let all = LocalJudge.tooShort + LocalJudge.excuse + LocalJudge.unconvincing + LocalJudge.grudging
        let britishisms = ["mate", "Honestly", "Cheeky", "kettle", "I'm afraid", "proper", "Off you pop", "tutting", "Right,", "bus ticket"]
        XCTAssertTrue(britishisms.allSatisfy { word in all.contains { $0.contains(word) } }, "each flavour of British shows up")
        for american in ["gotten", "awesome", "color", "gonna", "y'all", "dude", "buddy"] {
            XCTAssertFalse(all.contains { $0.lowercased().contains(american) }, american)
        }
        // Every excuse line still names the site, so the reply is about the right place.
        XCTAssertTrue(LocalJudge.excuse.allSatisfy { $0.contains("{host}") })
    }
}


@MainActor
final class GateTimeAndSchoolHoursTests: XCTestCase {
    private func gate() -> SiteGate {
        let suite = "arcx.tests.\(UUID().uuidString)"
        let g = SiteGate(defaults: UserDefaults(suiteName: suite)!)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        g.calendar = calendar
        return g
    }
    /// 2026-11-02 is a Monday.
    private func date(day: Int, hour: Int, minute: Int = 0, gate: SiteGate) -> Date {
        gate.calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
    }

    func testSchoolHoursOpenASiteOnlyOnSchoolDaysInsideTheWindow() {
        let g = gate()
        g.addDomain("youtube.com")
        g.addDomain("instagram.com")
        g.setOpenDuringSchool("youtube.com", true)
        let mondayMorning = date(day: 2, hour: 10, gate: g)
        XCTAssertFalse(g.isLocked(host: "www.youtube.com", now: mondayMorning), "YouTube is open in school hours")
        XCTAssertTrue(g.isLocked(host: "instagram.com", now: mondayMorning), "a site not marked stays gated")
        XCTAssertTrue(g.isLocked(host: "youtube.com", now: date(day: 2, hour: 16, gate: g)), "gated after school")
        XCTAssertTrue(g.isLocked(host: "youtube.com", now: date(day: 2, hour: 8, minute: 29, gate: g)), "gated before school")
        XCTAssertFalse(g.isLocked(host: "youtube.com", now: date(day: 2, hour: 8, minute: 30, gate: g)), "the start is inside")
        XCTAssertTrue(g.isLocked(host: "youtube.com", now: date(day: 2, hour: 15, minute: 30, gate: g)), "the end is outside")
        XCTAssertTrue(g.isLocked(host: "youtube.com", now: date(day: 7, hour: 10, gate: g)), "Saturday isn't a school day")
        g.schoolDays.insert(7)
        XCTAssertFalse(g.isLocked(host: "youtube.com", now: date(day: 7, hour: 10, gate: g)), "unless you add it")
        g.schoolEnd = g.schoolStart
        XCTAssertTrue(g.isLocked(host: "youtube.com", now: mondayMorning), "no hours means never open")
    }

    func testSchoolSettingsPersistAndFollowTheSite() {
        let suite = "arcx.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let a = SiteGate(defaults: defaults)
        XCTAssertEqual(a.schoolDays, [2, 3, 4, 5, 6]); XCTAssertEqual(a.schoolStart, 510); XCTAssertEqual(a.schoolEnd, 930)
        a.addDomain("youtube.com"); a.setOpenDuringSchool("youtube.com", true); a.schoolStart = 9 * 60
        a.setOpenDuringSchool("unlisted.com", true)
        let b = SiteGate(defaults: defaults)
        XCTAssertEqual(b.openDuringSchool, ["youtube.com"], "only gated sites can be marked")
        XCTAssertEqual(b.schoolStart, 540)
        b.removeDomain("youtube.com")
        XCTAssertTrue(b.openDuringSchool.isEmpty)
    }

    func testTheJudgeCanGiveLessThanTheMaximumButNeverMore() {
        let g = gate()
        g.addDomain("instagram.com")
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(g.unlock(host: "instagram.com", minutes: 5, now: t0), 5)
        XCTAssertTrue(g.isLocked(host: "instagram.com", now: t0.addingTimeInterval(5 * 60 + 1)), "five minutes means five")
        XCTAssertEqual(g.unlock(host: "instagram.com", minutes: 30, now: t0), g.unlockMinutes, "capped at the setting")
        XCTAssertEqual(g.unlock(host: "instagram.com", minutes: nil, now: t0), g.unlockMinutes)
        XCTAssertEqual(g.unlock(host: "instagram.com", minutes: 0, now: t0), 1, "at least a minute")
        XCTAssertEqual(g.unlock(host: "other.com", minutes: 5, now: t0), 0, "an ungated site isn't touched")
    }

    func testTheBuiltInJudgeScalesTimeToTheErrand() async {
        XCTAssertEqual(LocalJudge.minutes(for: "I need to reply to a client message"), 5)
        XCTAssertEqual(LocalJudge.minutes(for: "I need to finish my homework research for tomorrow"), 15)
        XCTAssertEqual(LocalJudge.minutes(for: "I have to sort something out with a thing today"), 10)
        let verdict = await LocalJudge().judge(reason: "I need to reply to a client message about the invoice deadline today", host: "x.com")
        XCTAssertTrue(verdict.approved); XCTAssertEqual(verdict.minutes, 5)
        let rejected = await LocalJudge().judge(reason: "bored", host: "x.com")
        XCTAssertNil(rejected.minutes)
    }

    func testTheAIsMinutesAreReadAndClamped() {
        XCTAssertEqual(ChatJudge.verdict(fromText: #"{"approved":true,"minutes":7,"reply":"Go."}"#)?.minutes, 7)
        XCTAssertEqual(ChatJudge.verdict(fromText: #"{"approved":true,"minutes":9999,"reply":"Go."}"#)?.minutes, 120)
        XCTAssertEqual(ChatJudge.verdict(fromText: #"{"approved":true,"minutes":-4,"reply":"Go."}"#)?.minutes, 1)
        XCTAssertNil(ChatJudge.verdict(fromText: #"{"approved":true,"reply":"Go."}"#)?.minutes)
        XCTAssertNil(ChatJudge.verdict(fromText: #"{"approved":false,"minutes":10,"reply":"No."}"#)?.minutes, "a refusal grants nothing")
        XCTAssertTrue(ChatJudge.system.contains("\"minutes\""))
    }
}


@MainActor
final class MemoryEconomyTests: XCTestCase {
    private func makeState() -> BrowserState {
        BrowserState(session: SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true).normalized())
    }

    func testEveryTabSharesOneProcessPool() throws {
        let state = makeState()
        let profile = try XCTUnwrap(state.currentProfile)
        let a = state.makeConfiguration(for: profile)
        let b = state.makeConfiguration(for: profile)
        XCTAssertTrue(a.processPool === b.processPool, "tabs share a pool, so same-site tabs can share a process")
        XCTAssertTrue(a.processPool === state.sharedProcessPool)
        XCTAssertTrue(a.websiteDataStore === b.websiteDataStore, "data stays per profile")
    }

    func testRestoredSessionTabsStayAsleepUntilYouOpenThem() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let session = SavedSession(name: "S", savedAt: Date(), profileID: space.profileID, entries: (1...5).map {
            .init(url: URL(string: "https://e\($0).example/")!, title: "T\($0)", spaceName: space.name, spaceID: space.id, pinned: false)
        })
        XCTAssertEqual(state.restoreSession(session).opened, 5)
        XCTAssertEqual(space.tabs.filter { $0.webView != nil }.count, 0, "no page loads and no web view exists yet")
        XCTAssertEqual(space.tabs.count, 5)
        XCTAssertEqual(space.tabs.compactMap { $0.title }.sorted(), ["T1", "T2", "T3", "T4", "T5"], "they still show their titles")

        let awake = try XCTUnwrap(state.newTab(url: URL(string: "https://now.example/")!, select: false))
        XCTAssertNotNil(awake.webView, "an ordinary new tab still loads at once")
        let lazy = try XCTUnwrap(state.newTab(url: URL(string: "https://later.example/")!, select: false, loadNow: false))
        XCTAssertNil(lazy.webView)
        XCTAssertTrue(lazy.isAsleep)
    }
}
