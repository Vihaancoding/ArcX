import XCTest
import WebKit
@testable import Wren

/// Private tabs share one ephemeral store, and nothing about them is saved or recorded.
@MainActor
final class PrivateTabTests: XCTestCase {
    private func makeState() -> BrowserState {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [],
                                    sidebarVisible: true).normalized()
        return BrowserState(session: session)
    }

    private func url(_ s: String) -> URL { URL(string: s)! }

    func testPrivateTabsAreNotInTheSessionRecord() throws {
        let state = makeState()
        let normal = try XCTUnwrap(state.newTab(url: url("https://example.com/kept"), select: false))
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        XCTAssertTrue(secret.isPrivate)
        XCTAssertTrue(state.currentSpace?.privateTabs.contains { $0 === secret } ?? false)

        let record = state.sessionRecord
        let savedIDs = record.spaces.flatMap { $0.tabs.map(\.id) + $0.pinned.map(\.id) }
        XCTAssertTrue(savedIDs.contains(normal.id))
        XCTAssertFalse(savedIDs.contains(secret.id))
        XCTAssertFalse(record.spaces.contains { $0.selectedTabID == secret.id },
                       "A selected private tab must not be saved as the selection")

        let data = try JSONEncoder().encode(record)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertFalse(json.contains("secret"))
        XCTAssertFalse(json.contains(secret.id.uuidString))
    }

    func testPrivateTabsAreNotRecordedInHistory() throws {
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: false))
        state.recordHistory(url: url("https://example.com/secret"), title: "Secret", in: secret)
        XCTAssertTrue(state.history.isEmpty)

        let normal = try XCTUnwrap(state.newTab(url: url("https://example.com/open"), select: false))
        state.recordHistory(url: url("https://example.com/open"), title: "Open", in: normal)
        XCTAssertEqual(state.history.map(\.url), [url("https://example.com/open")])
    }

    func testClosedPrivateTabsAreNotArchivedOrReopenable() throws {
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        state.closeTab(secret)
        XCTAssertTrue(state.archivedTabs.isEmpty)
        XCTAssertTrue(state.closedTabs.isEmpty)
        state.reopenClosedTab()
        XCTAssertTrue(state.allTabs.isEmpty, "⇧⌘T must not bring a private tab back")

        let other = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/other"), select: false))
        state.archiveTab(other)
        XCTAssertTrue(state.archivedTabs.isEmpty)
        state.recordClosed(other, in: try XCTUnwrap(state.currentSpace), reason: .closed)
        XCTAssertTrue(state.archivedTabs.isEmpty)
    }

    func testPrivateTabsAreNeverArchivedForInactivity() throws {
        // Older than any archive setting except Never (the default is 12 hours).
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: false))
        secret.lastActive = Date().addingTimeInterval(-60 * 24 * 3600)
        state.archiveStaleTodayTabs()
        XCTAssertTrue(state.currentSpace?.privateTabs.contains { $0 === secret } ?? false)
        XCTAssertTrue(state.archivedTabs.isEmpty)
    }

    func testPrivateTabsNeverSleep() async throws {
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: nil, select: false))
        _ = try XCTUnwrap(state.newTab(url: nil, select: true))
        XCTAssertNotNil(secret.webView)
        secret.lastActive = Date().addingTimeInterval(-3600)
        let slept = await state.sleepTab(secret)
        XCTAssertFalse(slept)
        XCTAssertNotNil(secret.webView)
    }

    func testPrivateTabsCannotBePinnedOrMoved() throws {
        let state = makeState()
        let space = try XCTUnwrap(state.currentSpace)
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: false))
        state.togglePin(secret)
        state.moveTab(secret, to: space, pinned: true, before: nil)
        XCTAssertFalse(secret.isPinned)
        XCTAssertTrue(space.pinnedTabs.isEmpty)
        XCTAssertTrue(space.tabs.isEmpty)
        XCTAssertEqual(space.privateTabs.count, 1)
    }

    func testEphemeralStoreIsSharedAndDroppedWithTheLastPrivateTab() throws {
        let state = makeState()
        XCTAssertNil(state.privateDataStore)
        let first = try XCTUnwrap(state.newPrivateTab(url: nil, select: false))
        let store = try XCTUnwrap(state.privateDataStore)
        XCTAssertFalse(store.isPersistent)
        XCTAssertEqual(first.webView?.configuration.websiteDataStore.isPersistent, false)

        let second = try XCTUnwrap(state.newPrivateTab(url: nil, select: false))
        XCTAssertTrue(state.privateDataStore === store, "Private tabs share one store")
        XCTAssertEqual(second.webView?.configuration.websiteDataStore.isPersistent, false)

        // A normal tab never uses it.
        let normal = try XCTUnwrap(state.newTab(url: nil, select: false))
        XCTAssertEqual(normal.webView?.configuration.websiteDataStore.isPersistent, true)

        state.closeTab(first)
        XCTAssertNotNil(state.privateDataStore, "Still one private tab open")
        state.closeTab(second)
        XCTAssertNil(state.privateDataStore, "The last private tab takes the store with it")

        _ = try XCTUnwrap(state.newPrivateTab(url: nil, select: false))
        let fresh = try XCTUnwrap(state.privateDataStore)
        XCTAssertFalse(fresh === store, "The next private tab starts with an empty store")
    }

    func testCloseAllPrivateTabsLeavesNormalTabs() throws {
        let state = makeState()
        let normal = try XCTUnwrap(state.newTab(url: url("https://example.com/a"), select: false))
        _ = state.newPrivateTab(url: url("https://example.com/p1"), select: false)
        _ = state.newPrivateTab(url: url("https://example.com/p2"), select: true)
        state.closeAllPrivateTabs()
        XCTAssertTrue(state.privateTabs.isEmpty)
        XCTAssertNil(state.privateDataStore)
        XCTAssertTrue(state.allTabs.contains { $0 === normal })
        XCTAssertTrue(state.archivedTabs.isEmpty)
    }

    func testPrivateTabsAreLeftOutOfDuplicateDetection() throws {
        let state = makeState()
        _ = state.newTab(url: url("https://example.com/same"), select: false)
        _ = state.newPrivateTab(url: url("https://example.com/same"), select: false)
        XCTAssertTrue(state.duplicateTabGroups().isEmpty)
    }
}
