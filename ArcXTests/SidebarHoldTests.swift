import XCTest
@testable import ArcX

/// The auto-hiding sidebar must stay open while one of its sheets, popovers or alerts is showing.
@MainActor
final class SidebarHoldTests: XCTestCase {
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

    func testHoldIsSetAndReleased() {
        let state = makeState()
        XCTAssertFalse(state.sidebarHeldOpen)
        state.setSidebarHold("space-editor", true)
        XCTAssertTrue(state.sidebarHeldOpen)
        state.setSidebarHold("space-editor", false)
        XCTAssertFalse(state.sidebarHeldOpen)
    }

    func testSeveralHoldsNeedEachReleased() {
        let state = makeState()
        state.setSidebarHold("space-editor", true)
        state.setSidebarHold("site-permissions", true)
        state.setSidebarHold("space-editor", false)
        XCTAssertTrue(state.sidebarHeldOpen, "the Site Controls popover still holds the sidebar")
        state.setSidebarHold("site-permissions", false)
        XCTAssertFalse(state.sidebarHeldOpen)
    }

    func testSettingTheSameHoldTwiceIsHarmless() {
        let state = makeState()
        state.setSidebarHold("space-editor", true)
        state.setSidebarHold("space-editor", true)
        state.setSidebarHold("space-editor", false)
        XCTAssertFalse(state.sidebarHeldOpen)
    }
}
