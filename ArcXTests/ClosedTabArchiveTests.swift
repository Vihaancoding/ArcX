import XCTest
@testable import ArcX

/// The Archive is the one list of closed tabs: every way a tab leaves the sidebar lands in it once.
@MainActor
final class ClosedTabArchiveTests: XCTestCase {
    private func makeState() -> BrowserState {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [],
                                    sidebarVisible: true).normalized()
        return BrowserState(session: session)
    }

    private func url(_ s: String) -> URL { URL(string: s)! }

    func testManuallyClosedTabIsArchivedWithMetadata() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        state.closeTab(tab)
        let entry = try XCTUnwrap(state.archivedTabs.last)
        XCTAssertEqual(entry.url, url("https://example.com/a"))
        XCTAssertEqual(entry.reason, .closed)
        XCTAssertEqual(entry.spaceID, space.id)
        XCTAssertEqual(entry.spaceName, space.name)
        XCTAssertEqual(entry.tabID, tab.id)
    }

    func testBlankAndNonWebTabsAreNotArchived() throws {
        let state = makeState()
        let blank = try XCTUnwrap(state.newTab(url: nil, select: false))
        state.closeTab(blank)
        XCTAssertTrue(state.archivedTabs.isEmpty)
    }

    func testClosingTheSameTabTwiceDoesNotDuplicate() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        state.archiveTab(tab)
        state.recordClosed(tab, in: try XCTUnwrap(state.currentSpace), reason: .closed)
        XCTAssertEqual(state.archivedTabs.filter { $0.tabID == tab.id }.count, 1)
    }

    func testArchiveThenRestoreThenCloseAgainListsOnce() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        state.archiveTab(tab)
        let item = try XCTUnwrap(state.archivedTabs.last)
        state.restoreArchived(item)
        XCTAssertTrue(state.archivedTabs.isEmpty)
        let restored = try XCTUnwrap(state.currentSpace?.tabs.first { $0.url == url("https://example.com/a") })
        state.closeTab(restored)
        XCTAssertEqual(state.archivedTabs.count, 1)
    }

    func testReopenClosedTabShortcutTakesItOutOfTheArchive() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        state.closeTab(tab)
        XCTAssertEqual(state.archivedTabs.count, 1)
        state.reopenClosedTab()
        XCTAssertTrue(state.archivedTabs.isEmpty, "Undoing a close must not leave a second copy in the Archive")
    }

    func testClearArchivesEveryUnpinnedTabButNotPinnedOnes() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let pinned = try XCTUnwrap(state.newTab(url: url("https://pinned.example/"), select: false))
        state.togglePin(pinned)
        _ = state.newTab(url: url("https://example.com/1"), select: false)
        _ = state.newTab(url: url("https://example.com/2"), select: false)
        state.clearUnpinnedTabs(in: space)
        XCTAssertEqual(state.archivedTabs.map(\.url.absoluteString).sorted(),
                       ["https://example.com/1", "https://example.com/2"])
        XCTAssertTrue(state.archivedTabs.allSatisfy { $0.reason == .cleared })
        XCTAssertTrue(space.pinnedTabs.contains { $0 === pinned })
    }

    func testAutomaticArchivingRecordsInactiveTabs() throws {
        UserDefaults.standard.set(1, forKey: BrowserState.archiveHoursKey)
        defer { UserDefaults.standard.removeObject(forKey: BrowserState.archiveHoursKey) }
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/old"), select: false))
        tab.lastActive = Date(timeIntervalSinceNow: -3 * 3600)
        state.archiveStaleTodayTabs()
        XCTAssertEqual(state.archivedTabs.last?.reason, .inactive)
        XCTAssertFalse(state.currentSpace?.tabs.contains { $0 === tab } ?? true)
    }

    func testRestoreReturnsToTheOriginalSpaceNotTheCurrentOne() throws {
        let state = makeState()
        let profile = try XCTUnwrap(state.profiles.first)
        let first = try XCTUnwrap(state.currentSpace)
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        state.closeTab(tab)
        let second = state.addSpace(name: "Other", colorHex: "#336699", icon: "circle", profile: profile)
        XCTAssertEqual(state.currentSpace?.id, second.id)
        state.restoreArchived(try XCTUnwrap(state.archivedTabs.last))
        XCTAssertTrue(first.tabs.contains { $0.url == url("https://example.com/a") })
        XCTAssertFalse(second.tabs.contains { $0.url == url("https://example.com/a") })
    }

    // MARK: Tidy

    func testTidyArchivesDuplicatesKeepingTheSelectedOne() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let a1 = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        let b = try XCTUnwrap(state.newTab(url: url("https://other.com/b"), select: false))
        let a2 = try XCTUnwrap(state.newTab(url: url("https://example.com/a#section"), select: true))
        let result = state.tidyTabs(in: space)
        XCTAssertEqual(result.archived, 1)
        XCTAssertTrue(space.tabs.contains { $0 === a2 }, "the selected duplicate is kept")
        XCTAssertFalse(space.tabs.contains { $0 === a1 })
        XCTAssertTrue(space.tabs.contains { $0 === b })
        XCTAssertEqual(state.archivedTabs.last?.reason, .tidied)
    }

    func testTidyOnAnEmptyOrTidySpaceChangesNothing() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        space.tabs.removeAll()
        XCTAssertEqual(state.tidyTabs(in: space), BrowserState.TidyResult())
        XCTAssertEqual(BrowserState.TidyResult().message, "Already tidy")
        _ = state.newTab(url: url("https://example.com/1"), select: false)
        XCTAssertEqual(state.tidyTabs(in: space), BrowserState.TidyResult())
        XCTAssertTrue(state.archivedTabs.isEmpty)
    }

    func testTidyGroupsBySiteAndLeavesPinnedAndOtherSpacesAlone() throws {
        let state = makeState()
        let profile = try XCTUnwrap(state.profiles.first)
        let space = try XCTUnwrap(state.currentSpace)
        let pinned = try XCTUnwrap(state.newTab(url: url("https://pinned.example/"), select: false))
        state.togglePin(pinned)
        let a1 = try XCTUnwrap(state.newTab(url: url("https://a.com/1"), select: false))
        let b1 = try XCTUnwrap(state.newTab(url: url("https://b.com/1"), select: false))
        let a2 = try XCTUnwrap(state.newTab(url: url("https://a.com/2"), select: false))
        let other = state.addSpace(name: "Other", colorHex: "#336699", icon: "circle", profile: profile)
        let foreign = try XCTUnwrap(state.newTab(url: url("https://a.com/1"), in: other, select: false))
        let result = state.tidyTabs(in: space)
        XCTAssertTrue(result.regrouped)
        // New tabs go to the top, so a2 is seen first: its site group comes first, then b.com.
        XCTAssertEqual(space.tabs.map(\.id), [a2.id, a1.id, b1.id])
        XCTAssertTrue(space.pinnedTabs.contains { $0 === pinned })
        XCTAssertTrue(other.tabs.contains { $0 === foreign }, "another Space's tabs are untouched")
        XCTAssertTrue(state.archivedTabs.isEmpty)
    }

    func testTidyNeverClosesTabsWithRunningDownloads() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let a1 = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        let a2 = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        a1.activeDownloads = 1   // the older duplicate is still downloading
        _ = state.tidyTabs(in: space)
        XCTAssertTrue(space.tabs.contains { $0 === a2 })
        XCTAssertTrue(space.tabs.contains { $0 === a1 })
    }

    // MARK: Persistence

    func testArchiveEntriesSurviveEncodingAndOldFilesStillLoad() throws {
        let entry = ArchivedTab(title: "T", url: url("https://example.com"), faviconURL: nil, spaceName: "S",
                                archivedAt: Date(timeIntervalSince1970: 1_000), customIcon: nil, customIconColor: nil,
                                customTitle: nil, tabID: UUID(), spaceID: UUID(), reason: .tidied, wasPinned: false)
        let decoded = try JSONDecoder().decode([ArchivedTab].self, from: JSONEncoder().encode([entry]))
        XCTAssertEqual(decoded, [entry])

        let legacy = """
        [{"id":"\(UUID().uuidString)","title":"Old","url":"https://old.example","spaceName":"Work","archivedAt":0}]
        """
        let old = try JSONDecoder().decode([ArchivedTab].self, from: Data(legacy.utf8))
        XCTAssertEqual(old.first?.title, "Old")
        XCTAssertNil(old.first?.reason)
    }

    // MARK: ⌘T

    func testToggleCommandBarOpensThenCloses() {
        let state = makeState()
        XCTAssertFalse(state.commandBarVisible)
        state.toggleCommandBar()
        XCTAssertTrue(state.commandBarVisible)
        XCTAssertTrue(state.commandBarOpensNewTab, "⌘T opens the bar for a new tab")
        state.toggleCommandBar()
        XCTAssertFalse(state.commandBarVisible)
        state.toggleCommandBar()
        XCTAssertTrue(state.commandBarVisible, "repeatable")
    }
}
