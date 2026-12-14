import XCTest
@testable import Wren

/// Window sheets show whether or not the sidebar is there, one at a time; the find bar follows
/// the tab; Esc goes to the find bar and tab rename before a Peek; the swipe frame survives the
/// overlay sidebar closing after the docked one appeared; cancelled drags clear themselves.
@MainActor
final class WindowSheetAndFindBarTests: XCTestCase {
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

    // MARK: S1 / S11 window sheets

    func testSpaceSheetIsPendingWithOrWithoutTheSidebar() {
        let state = makeState()
        XCTAssertTrue(state.pendingWindowSheets(sidebarDocked: false).isEmpty)
        state.spaceSheet = .create
        XCTAssertEqual(state.pendingWindowSheets(sidebarDocked: true), [.space])
        XCTAssertEqual(state.pendingWindowSheets(sidebarDocked: false), [.space])
        state.dismissWindowSheet(.space)
        XCTAssertNil(state.spaceSheet)
    }

    func testRenameAndIconPickerSheetsOnlyWithoutADockedSidebar() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/"), select: true))
        state.beginRename(tab)
        XCTAssertEqual(state.pendingWindowSheets(sidebarDocked: true), [])
        XCTAssertEqual(state.pendingWindowSheets(sidebarDocked: false), [.rename])
        state.dismissWindowSheet(.rename)
        XCTAssertNil(state.renamingTabID)
    }

    func testASecondSheetRequestWaitsForTheFirst() {
        let state = makeState()
        state.spaceSheet = .create
        var shown = BrowserState.nextWindowSheet(showing: nil, pending: state.pendingWindowSheets(sidebarDocked: true))
        XCTAssertEqual(shown, .space)

        // A note is asked for while the Space editor is up: the editor stays.
        state.noteDraft = NoteDraft(url: url("https://example.com/"), pageTitle: "Example")
        shown = BrowserState.nextWindowSheet(showing: shown, pending: state.pendingWindowSheets(sidebarDocked: true))
        XCTAssertEqual(shown, .space)

        // The editor closes; the note comes next.
        state.dismissWindowSheet(.space)
        shown = BrowserState.nextWindowSheet(showing: shown, pending: state.pendingWindowSheets(sidebarDocked: true))
        XCTAssertEqual(shown, .note)
        state.dismissWindowSheet(.note)
        shown = BrowserState.nextWindowSheet(showing: shown, pending: state.pendingWindowSheets(sidebarDocked: true))
        XCTAssertNil(shown)
    }

    // MARK: S8 find bar

    func testFindBarClosesWhenTheTabChanges() throws {
        let state = makeState()
        let first = try XCTUnwrap(state.newTab(url: url("https://example.com/one"), select: true))
        let second = try XCTUnwrap(state.newTab(url: url("https://example.com/two"), select: false))
        state.showFindBar()
        XCTAssertTrue(state.findBarVisible)
        state.select(first)
        XCTAssertTrue(state.findBarVisible, "selecting the same tab keeps it")
        state.select(second)
        XCTAssertFalse(state.findBarVisible)
    }

    func testFindBarClosesWithTheLastTab() throws {
        let state = makeState()
        let only = try XCTUnwrap(state.newTab(url: url("https://example.com/one"), select: true))
        state.showFindBar()
        state.closeTab(only)
        XCTAssertNil(state.selectedTab)
        XCTAssertFalse(state.findBarVisible)
    }

    // MARK: S4 Esc and Peek

    func testEscClosesPeekOnlyWhenNothingElseWantsIt() throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("about:blank"), select: true))
        XCTAssertFalse(state.escapeClosesPeek)
        state.openPeek(url("about:blank"), from: tab)
        XCTAssertNotNil(state.peekTab)
        XCTAssertTrue(state.escapeClosesPeek)
        state.findBarVisible = true
        XCTAssertFalse(state.escapeClosesPeek)
        state.findBarVisible = false
        state.renamingTabID = tab.id
        XCTAssertFalse(state.escapeClosesPeek)
        state.renamingTabID = nil
        state.commandBarVisible = true
        XCTAssertFalse(state.escapeClosesPeek)
        state.commandBarVisible = false
        state.closePeek()
        XCTAssertFalse(state.escapeClosesPeek)
    }

    // MARK: S2 swipe frame

    func testOverlayClosingLateDoesNotClearTheDockedFrame() {
        let swipe = SpaceSwipeController()
        let overlay = UUID(), docked = UUID()
        swipe.reportSidebarFrame(CGRect(x: 8, y: 8, width: 240, height: 680), owner: overlay)
        swipe.reportSidebarFrame(CGRect(x: 0, y: 0, width: 250, height: 700), owner: docked)
        swipe.clearSidebarFrame(owner: overlay)
        XCTAssertEqual(swipe.sidebarFrame.width, 250)
        swipe.clearSidebarFrame(owner: docked)
        XCTAssertEqual(swipe.sidebarFrame, .zero)
    }

    // MARK: S10 cancelled drag

    func testDragEndsOnItsOwnOnceTheButtonIsUp() async throws {
        let state = makeState()
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/"), select: false))
        state.beginDrag(tab: tab)
        XCTAssertNotNil(state.draggingTabID)
        // No mouse button is down in a unit test, so the drag counts as dropped nowhere.
        try await Task.sleep(for: .milliseconds(1_200))
        XCTAssertNil(state.draggingTabID)
    }
}
