import XCTest
@testable import ArcX

/// Favorites belong to a space, clicking one reuses the current tab, and the active outline is
/// derived from the tab's URL.
@MainActor
final class FavoritesTests: XCTestCase {
    private func url(_ string: String) -> URL { URL(string: string)! }

    /// "School" (Google Classroom, Toddle) and "Personal" (YouTube), on one profile.
    private func makeState() -> (BrowserState, school: Space, personal: Space) {
        let profileID = UUID()
        let school = SpaceRecord(id: UUID(), name: "School", colorHex: Space.palette[0], icon: "book.fill",
                                 profileID: profileID, pinned: [], tabs: [],
                                 favorites: [Bookmark(title: "Classroom", url: url("https://classroom.google.com/")),
                                             Bookmark(title: "Toddle", url: url("https://web.toddleapp.com/"))])
        let personal = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[1], icon: "house.fill",
                                   profileID: profileID, pinned: [], tabs: [],
                                   favorites: [Bookmark(title: "YouTube", url: url("https://www.youtube.com/"))])
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: profileID, name: "Default")],
                                    spaces: [school, personal], selectedSpaceID: school.id,
                                    favorites: [], sidebarVisible: true)
        let state = BrowserState(session: session)
        return (state, state.spaces[0], state.spaces[1])
    }

    // MARK: Per space

    func testSwitchingSpacesSwitchesFavorites() {
        let (state, school, personal) = makeState()
        XCTAssertEqual(state.favorites.map(\.title), ["Classroom", "Toddle"])

        state.selectSpace(personal)
        XCTAssertEqual(state.favorites.map(\.title), ["YouTube"])

        state.selectSpace(school)
        XCTAssertEqual(state.favorites.map(\.title), ["Classroom", "Toddle"])
    }

    func testAddingAndRemovingOnlyAffectsTheCurrentSpace() {
        let (state, school, personal) = makeState()

        state.addFavorite(Bookmark(title: "Docs", url: url("https://docs.google.com/")), at: nil)
        XCTAssertEqual(school.favorites.map(\.title), ["Classroom", "Toddle", "Docs"])
        XCTAssertEqual(personal.favorites.map(\.title), ["YouTube"])

        state.removeFavorite(school.favorites[0])
        XCTAssertEqual(school.favorites.map(\.title), ["Toddle", "Docs"])
        XCTAssertEqual(personal.favorites.map(\.title), ["YouTube"])
    }

    func testAddingAnEquivalentAddressDoesNotDuplicate() {
        let (state, school, _) = makeState()
        state.addFavorite(Bookmark(title: "Classroom again", url: url("http://www.classroom.google.com")), at: nil)
        XCTAssertEqual(school.favorites.count, 2)
    }

    func testFavoritesPersistPerSpace() throws {
        let (_, school, personal) = makeState()
        let data = try JSONEncoder().encode(SessionRecord(version: SessionRecord.currentVersion,
                                                          spaces: [school.record, personal.record],
                                                          favorites: [], sidebarVisible: true))
        let decoded = try JSONDecoder().decode(SessionRecord.self, from: data).normalized()
        let restored = decoded.spaces.map { Space(record: $0) }

        XCTAssertEqual(restored[0].favorites.map(\.title), ["Classroom", "Toddle"])
        XCTAssertEqual(restored[1].favorites.map(\.title), ["YouTube"])
    }

    // MARK: Clicking a favorite

    func testClickingAFavoriteReusesTheCurrentTab() throws {
        let (state, school, _) = makeState()
        let youtube = try XCTUnwrap(state.newTab(url: url("https://www.youtube.com/watch?v=1")))
        XCTAssertEqual(school.tabs.count, 1)

        state.openFavorite(school.favorites[0])

        XCTAssertEqual(school.tabs.count, 1, "No Today tab is created")
        XCTAssertTrue(state.selectedTab === youtube)
        XCTAssertEqual(youtube.url, url("https://classroom.google.com/"))
        XCTAssertTrue(state.allTabs.count == 1)
    }

    func testClickingAFavoriteWithNoTabOpensOne() {
        let (state, school, _) = makeState()
        XCTAssertNil(state.selectedTab)

        state.openFavorite(school.favorites[1])

        XCTAssertEqual(school.tabs.count, 1)
        XCTAssertEqual(state.selectedTab?.url, url("https://web.toddleapp.com/"))
    }

    // MARK: Active state follows the URL

    func testActiveStateIsDerivedFromTheAddress() {
        let google = url("https://www.google.com/")

        XCTAssertTrue(FavoriteMatch.matches(google, url("https://www.google.com/")))
        XCTAssertTrue(FavoriteMatch.matches(google, url("https://google.com")), "www and trailing slash")
        XCTAssertTrue(FavoriteMatch.matches(google, url("http://GOOGLE.com/")), "scheme and case")
        XCTAssertTrue(FavoriteMatch.matches(google, url("https://www.google.com/#top")), "fragment")
        XCTAssertTrue(FavoriteMatch.matches(google, url("https://www.google.com/?hl=en")), "tracking query")
        XCTAssertTrue(FavoriteMatch.matches(google, url("https://www.google.com:443/")), "default port")

        XCTAssertFalse(FavoriteMatch.matches(google, url("https://www.google.com/search?q=cats")))
        XCTAssertFalse(FavoriteMatch.matches(google, url("https://www.youtube.com/")))
        XCTAssertFalse(FavoriteMatch.matches(google, url("https://mail.google.com/")), "other subdomains")
        XCTAssertFalse(FavoriteMatch.matches(google, nil))
    }

    func testFavoriteWithAQueryNeedsThatQuery() {
        let playlist = url("https://www.youtube.com/playlist?list=A&x=1")
        XCTAssertTrue(FavoriteMatch.matches(playlist, url("https://youtube.com/playlist?x=1&list=A")), "parameter order")
        XCTAssertFalse(FavoriteMatch.matches(playlist, url("https://www.youtube.com/playlist?list=B&x=1")))
        XCTAssertFalse(FavoriteMatch.matches(playlist, url("https://www.youtube.com/playlist")))
    }

    func testOutlineFollowsNavigationAndDoesNotLeakBetweenSpaces() throws {
        let (state, school, personal) = makeState()
        let classroom = school.favorites[0]
        let youtube = personal.favorites[0]
        let tab = try XCTUnwrap(state.newTab(url: url("https://example.com/")))
        func active(_ favorite: Bookmark) -> Bool { FavoriteMatch.matches(favorite.url, state.selectedTab?.url) }

        state.openFavorite(classroom)
        XCTAssertTrue(active(classroom))
        XCTAssertFalse(active(school.favorites[1]), "Unrelated favorites stay inactive")

        tab.url = url("https://www.youtube.com/")          // navigate manually
        XCTAssertFalse(active(classroom))
        tab.url = url("https://classroom.google.com")      // and back
        XCTAssertTrue(active(classroom))

        state.selectSpace(personal)                        // Personal has no tab selected yet
        XCTAssertFalse(active(youtube), "Classroom's tab does not light up YouTube in another space")
        XCTAssertNil(state.selectedTab)

        state.selectSpace(school)
        XCTAssertTrue(active(classroom), "Back in School the outline reflects the tab again")
    }
}

/// Switching spaces only changes which space is current: each space's favorites keep their order
/// and identity (what the sidebar keys its tiles on), so nothing can be duplicated or carried over.
@MainActor
final class FavoritesSpaceSwitchingTests: XCTestCase {
    func testSwitchingBackAndForthKeepsFavoriteIdentities() throws {
        let profile = UUID()
        func space(_ name: String, _ titles: [String]) -> SpaceRecord {
            SpaceRecord(id: UUID(), name: name, colorHex: Space.palette[0], icon: "star.fill", profileID: profile,
                        pinned: [], tabs: [],
                        favorites: titles.map { Bookmark(title: $0, url: URL(string: "https://\($0.lowercased()).example/")!) })
        }
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: profile, name: "Default")],
                                    spaces: [space("A", ["One", "Two", "Three"]), space("B", []), space("C", ["Four"])],
                                    favorites: [], sidebarVisible: true)
        let state = BrowserState(session: session)
        let ids = state.spaces.map { $0.favorites.map(\.id) }

        for index in [1, 2, 0, 2, 1, 0] {
            state.selectSpace(state.spaces[index], animated: false)
            XCTAssertEqual(state.favorites.map(\.id), ids[index], "Only the current space's favorites are shown")
        }
        XCTAssertEqual(state.spaces.map { $0.favorites.map(\.id) }, ids, "Switching never edits any space's favorites")
        XCTAssertTrue(state.spaces[1].favorites.isEmpty, "An empty space stays empty")
    }
}
