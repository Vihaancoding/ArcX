import XCTest
@testable import ArcX

/// A tab that leaves the sidebar by archiving must land in the archive (shown in the Library
/// and in History), and restoring it must put it back as an open tab.
@MainActor
final class ArchiveLifecycleTests: XCTestCase {
    private func makeState() -> BrowserState {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [],
                                    sidebarVisible: true).normalized()
        return BrowserState(session: session)
    }

    func testArchivingMovesTheTabFromTodayIntoTheArchive() throws {
        let state = makeState()
        let url = try XCTUnwrap(URL(string: "https://example.com/archive-me"))
        let tab = try XCTUnwrap(state.newTab(url: url, select: false))
        let space = try XCTUnwrap(state.currentSpace)
        XCTAssertTrue(space.tabs.contains { $0 === tab })

        state.archiveTab(tab)

        XCTAssertFalse(space.tabs.contains { $0 === tab }, "An archived tab leaves the Today list")
        XCTAssertEqual(state.archivedTabs.last?.url, url)
        XCTAssertEqual(state.archivedTabs.last?.spaceName, space.name)
    }

    func testRestoringAnArchivedTabReopensItAndEmptiesTheArchive() throws {
        let state = makeState()
        let url = try XCTUnwrap(URL(string: "https://example.com/restore-me"))
        let tab = try XCTUnwrap(state.newTab(url: url, select: false))
        state.archiveTab(tab)
        let item = try XCTUnwrap(state.archivedTabs.last)

        state.restoreArchived(item)

        XCTAssertFalse(state.archivedTabs.contains { $0.id == item.id })
        XCTAssertTrue(state.currentSpace?.tabs.contains { $0.url == url } ?? false)
    }

    func testLibraryAndHistoryStartClosedOnTheirDefaults() {
        let state = makeState()

        XCTAssertFalse(state.libraryVisible)
        XCTAssertEqual(state.historySection, .history)

        state.libraryAnchor = .toolbar
        XCTAssertTrue(state.libraryVisible, "Either Library button counts as the Library being open")
    }
}
