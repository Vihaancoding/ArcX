import XCTest
@testable import ArcX

/// Nothing about a private tab reaches disk through notes, the reading queue, captures, saved
/// sessions, Favorites or the Downloads list.
@MainActor
final class PrivateSavingTests: XCTestCase {
    private func url(_ s: String) -> URL { URL(string: s)! }

    private func makeState() -> BrowserState {
        let profileID = UUID()
        let space = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: "house.fill",
                                profileID: profileID, pinned: [], tabs: [], favorites: [])
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: profileID, name: "Default")],
                                    spaces: [space], selectedSpaceID: space.id,
                                    favorites: [], sidebarVisible: true)
        return BrowserState(session: session)
    }

    // MARK: F1 Save Session

    func testSaveSessionLeavesPrivateTabsOut() throws {
        let state = makeState()
        _ = try XCTUnwrap(state.newTab(url: url("https://example.com/kept"), select: false))
        _ = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        XCTAssertTrue(state.saveSession(named: "Mine"))
        let saved = try XCTUnwrap(state.workspace.sessions(profileID: state.currentProfileID).first)
        XCTAssertEqual(saved.entries.map(\.url), [url("https://example.com/kept")])
    }

    func testSaveSessionWithOnlyPrivateTabsSavesNothing() throws {
        let state = makeState()
        _ = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        XCTAssertFalse(state.saveSession(named: "Mine"))
        XCTAssertTrue(state.workspace.sessions(profileID: state.currentProfileID).isEmpty)
    }

    // MARK: F2 Notes, reading queue, capture

    func testPrivatePageIsNotSavedToNotesOrReadingQueue() throws {
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        XCTAssertTrue(state.selectedTab === secret)

        state.beginNote()
        XCTAssertNil(state.noteDraft)
        XCTAssertEqual(state.notice, BrowserState.privateSaveNotice)

        state.notice = nil
        state.saveCurrentPageToReadingQueue()
        XCTAssertTrue(state.workspace.readingQueue(profileID: state.currentProfileID).isEmpty)
        XCTAssertEqual(state.notice, BrowserState.privateSaveNotice)

        state.notice = nil
        state.capturePage()
        XCTAssertTrue(state.workspace.captures(profileID: state.currentProfileID).isEmpty)
        XCTAssertEqual(state.notice, BrowserState.privateSaveNotice)

        state.notice = nil
        state.quickCapture(.link, text: "")
        XCTAssertTrue(state.workspace.captures(profileID: state.currentProfileID).isEmpty)
        XCTAssertTrue(state.workspace.readingQueue(profileID: state.currentProfileID).isEmpty)
        XCTAssertEqual(state.notice, BrowserState.privateSaveNotice)
    }

    func testTypedLinkOnAPrivateTabDoesNotTakeThePrivateTitle() throws {
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        secret.title = "Secret title"
        state.quickCapture(.link, text: "https://example.org/typed")
        let item = try XCTUnwrap(state.workspace.captures(profileID: state.currentProfileID).first)
        XCTAssertEqual(item.url, url("https://example.org/typed"))
        XCTAssertFalse(item.text.contains("Secret"))
    }

    func testNormalPageIsStillSaved() throws {
        let state = makeState()
        _ = try XCTUnwrap(state.newTab(url: url("https://example.com/open"), select: true))
        state.beginNote()
        XCTAssertNotNil(state.noteDraft)
        state.noteDraft = nil
        state.saveCurrentPageToReadingQueue()
        XCTAssertEqual(state.workspace.readingQueue(profileID: state.currentProfileID).count, 1)
    }

    // MARK: F8 Recent tabs

    func testEmptyTabSearchLeavesPrivateTabsOutButATypedOneFindsThem() throws {
        let state = makeState()
        _ = try XCTUnwrap(state.newTab(url: url("https://example.com/open"), select: false))
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: false))
        let recent = TabTools.search("", in: state.spaces, profileID: state.currentProfileID)
        XCTAssertFalse(recent.contains { $0.tab === secret })
        XCTAssertEqual(recent.count, 1)
        let typed = TabTools.search("secret", in: state.spaces, profileID: state.currentProfileID)
        XCTAssertTrue(typed.contains { $0.tab === secret })
    }

    // MARK: S6 Favorites

    func testPrivateTabCannotBecomeAFavorite() throws {
        let state = makeState()
        let secret = try XCTUnwrap(state.newPrivateTab(url: url("https://example.com/secret"), select: true))
        state.addToFavorites(secret, at: 0)
        state.addToFavorites(secret)
        XCTAssertTrue(state.favorites.isEmpty)

        state.beginDrag(tab: secret)
        XCTAssertTrue(state.draggingPrivateTab)
        state.endDrag()
        XCTAssertFalse(state.draggingPrivateTab)

        let normal = try XCTUnwrap(state.newTab(url: url("https://example.com/open"), select: false))
        state.beginDrag(tab: normal)
        XCTAssertFalse(state.draggingPrivateTab)
        state.endDrag()
        state.addToFavorites(normal, at: nil)
        XCTAssertEqual(state.favorites.map(\.url), [url("https://example.com/open")])
    }

    // MARK: F9 Downloads

    private struct FakeDownload: Equatable {
        let name: String
        let isPrivate: Bool
        let isActive: Bool
    }

    func testPrivateDownloadsLeaveTheListWhenPrivateTabsClose() {
        let items = [FakeDownload(name: "public.zip", isPrivate: false, isActive: false),
                     FakeDownload(name: "secret.pdf", isPrivate: true, isActive: false),
                     FakeDownload(name: "running.dmg", isPrivate: true, isActive: true),
                     FakeDownload(name: "public-running.zip", isPrivate: false, isActive: true)]
        let kept = DownloadManager.keptAfterPrivateTabsClose(items, isPrivate: { $0.isPrivate }, isActive: { $0.isActive })
        XCTAssertEqual(kept.map(\.name), ["public.zip", "running.dmg", "public-running.zip"])
    }
}
