import XCTest
@testable import ArcX

/// Favorites belong to a space, like its pinned tabs: switching spaces swaps the grid, and adding,
/// removing, reordering and saving only ever touch one space.
@MainActor
final class SpaceFavoritesTests: XCTestCase {
    private func url(_ host: String) -> URL { URL(string: "https://\(host)/")! }

    /// "School" and "Personal" on one profile, plus "Work" on its own profile. School is selected.
    private func makeState() -> (BrowserState, school: Space, personal: Space, work: Space) {
        let shared = UUID()
        let workProfile = UUID()
        func space(_ name: String, _ profile: UUID) -> SpaceRecord {
            SpaceRecord(id: UUID(), name: name, colorHex: Space.palette[0], icon: Space.icons[0],
                        profileID: profile, pinned: [], tabs: [])
        }
        let records = [space("School", shared), space("Personal", shared), space("Work", workProfile)]
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: shared, name: "Default"),
                                               ProfileRecord(id: workProfile, name: "Work")],
                                    spaces: records, selectedSpaceID: records[0].id, sidebarVisible: true)
        let state = BrowserState(session: session)
        return (state, state.spaces[0], state.spaces[1], state.spaces[2])
    }

    private func titles(_ space: Space) -> [String] { space.favorites.map { $0.title } }
    private func titles(_ state: BrowserState) -> [String] { state.favorites.map { $0.title } }

    private func add(_ title: String, to state: BrowserState) {
        state.addFavorite(Bookmark(title: title, url: url("\(title.lowercased()).example")), at: nil)
    }

    // MARK: Switching spaces

    func testFavoriteCreatedInSpaceAIsAbsentInSpaceB() {
        let (state, school, personal, _) = makeState()

        add("Classroom", to: state)
        XCTAssertEqual(titles(state), ["Classroom"])

        state.selectSpace(personal)
        XCTAssertTrue(state.favorites.isEmpty, "Personal has no favorites of its own yet")
        XCTAssertTrue(personal.favorites.isEmpty)
        XCTAssertEqual(titles(school), ["Classroom"])
    }

    func testEachSpaceShowsOnlyItsOwnFavorites() {
        let (state, school, personal, _) = makeState()
        for title in ["Classroom", "Toddle", "Docs"] { add(title, to: state) }
        state.selectSpace(personal)
        for title in ["YouTube", "Gmail", "Spotify"] { add(title, to: state) }

        XCTAssertEqual(titles(state), ["YouTube", "Gmail", "Spotify"])
        state.selectSpace(school)
        XCTAssertEqual(titles(state), ["Classroom", "Toddle", "Docs"])
        state.selectSpace(personal)
        XCTAssertEqual(titles(state), ["YouTube", "Gmail", "Spotify"])
    }

    func testTheSameSiteCanBeAFavoriteInTwoSpacesIndependently() {
        let (state, school, personal, _) = makeState()
        add("Docs", to: state)
        state.selectSpace(personal)
        add("Docs", to: state)

        XCTAssertNotEqual(school.favorites[0].id, personal.favorites[0].id)
        state.removeFavorite(personal.favorites[0])

        XCTAssertTrue(personal.favorites.isEmpty)
        XCTAssertEqual(titles(school), ["Docs"], "Removing Personal's Docs must leave School's")
    }

    // MARK: Editing touches one space

    func testReorderingInAKeepsBUnchanged() {
        let (state, school, personal, _) = makeState()
        for title in ["A1", "A2", "A3"] { add(title, to: state) }
        state.selectSpace(personal)
        for title in ["B1", "B2", "B3"] { add(title, to: state) }
        state.selectSpace(school)

        state.moveFavorite(school.favorites[2], before: school.favorites[0])
        state.moveFavorite(school.favorites[1], before: nil)

        XCTAssertEqual(titles(school), ["A3", "A2", "A1"])
        XCTAssertEqual(titles(personal), ["B1", "B2", "B3"])
    }

    func testDeletingInAKeepsBUnchanged() {
        let (state, school, personal, _) = makeState()
        for title in ["A1", "A2"] { add(title, to: state) }
        state.selectSpace(personal)
        for title in ["B1", "B2"] { add(title, to: state) }
        state.selectSpace(school)

        state.removeFavorite(school.favorites[0])

        XCTAssertEqual(titles(school), ["A2"])
        XCTAssertEqual(titles(personal), ["B1", "B2"])
    }

    func testAddingATabAddsToTheCurrentSpaceOnly() {
        let (state, school, personal, work) = makeState()
        let tab = BrowserTab(url: url("classroom.example"), title: "Classroom")
        school.tabs = [tab]

        state.addToFavorites(tab)
        state.addToFavorites(tab)

        XCTAssertEqual(titles(school), ["Classroom"], "Adding the same page twice changes nothing")
        XCTAssertTrue(personal.favorites.isEmpty)
        XCTAssertTrue(work.favorites.isEmpty)
    }

    func testDroppingIntoFavoritesAddsToThatSpace() {
        let (state, school, personal, _) = makeState()
        let tab = BrowserTab(url: url("toddle.example"), title: "Toddle")
        school.tabs = [tab]
        TabDrag.addToFavorites(.url(url("docs.example")), state: state, space: school, before: nil)
        TabDrag.addToFavorites(.tab(tab), state: state, space: school, before: school.favorites.first)

        XCTAssertEqual(school.favorites.map { $0.url.host() }, ["toddle.example", "docs.example"])
        XCTAssertTrue(personal.favorites.isEmpty)
    }

    func testDroppingAnotherSpacesFavoriteMovesItThere() throws {
        let (state, school, personal, _) = makeState()
        add("Classroom", to: state)
        add("Docs", to: state)
        let classroom = school.favorites[0]
        state.openFavorite(classroom)
        state.selectSpace(personal)
        add("YouTube", to: state)

        // A drag that started in School and switched to Personal before dropping.
        TabDrag.addToFavorites(.favorite(classroom), state: state, space: personal, before: personal.favorites.first)

        XCTAssertEqual(titles(personal), ["Classroom", "YouTube"])
        XCTAssertEqual(titles(school), ["Docs"])
        XCTAssertNil(school.favoriteTabs[classroom.id], "Its tab used School's profile and is closed")
    }

    // MARK: Arc import

    func testArcFavoritesKeepTheirArcProfile() throws {
        let json = """
        {"sidebar":{"containers":[{"items":{
          "favA":{"id":"favA","childrenIds":["t1"],
                  "data":{"itemContainer":{"containerType":{"topApps":{"_0":{"default":{}}}}}}},
          "t1":{"id":"t1","title":"YouTube","data":{"tab":{"savedURL":"https://youtube.com/"}}},
          "favB":{"id":"favB","childrenIds":["t2"],
                  "data":{"itemContainer":{"containerType":{"topApps":{"_0":{"custom":{"_0":{"directoryBasename":"Profile 1"}}}}}}}},
          "t2":{"id":"t2","title":"Classroom","data":{"tab":{"savedURL":"https://classroom.google.com/"}}}
        }}]}}
        """
        let parsed = try ArcSidebarParser.parse(data: Data(json.utf8))
        let profiles = Dictionary(uniqueKeysWithValues: parsed.favorites.map { ($0.title, $0.profile) })

        XCTAssertEqual(profiles["YouTube"], "Default")
        XCTAssertEqual(profiles["Classroom"], "Profile 1")
    }

    // MARK: Favorite tabs

    func testFavoriteTabBelongsToItsSpace() throws {
        let (state, school, personal, work) = makeState()
        add("Classroom", to: state)
        let favorite = school.favorites[0]

        state.openFavorite(favorite)
        let tab = try XCTUnwrap(state.selectedTab)
        XCTAssertTrue(state.isFavoriteTab(tab))
        XCTAssertTrue(state.owner(of: tab) === school)
        XCTAssertNil(state.space(containing: tab), "A favorite's tab has no row in the tab list")
        XCTAssertTrue(school.allTabs.isEmpty)

        state.selectSpace(personal)
        XCTAssertNil(state.selectedTab, "School's favorite tab must not show in Personal")
        state.selectSpace(work)
        XCTAssertNil(state.selectedTab)
        state.selectSpace(school)
        XCTAssertTrue(state.selectedTab === tab, "Coming back shows School's favorite tab again")
        XCTAssertTrue(school.favoriteTabs[favorite.id] === tab)
    }

    func testRemovingAFavoriteClosesItsTab() throws {
        let (state, school, _, _) = makeState()
        add("Classroom", to: state)
        let favorite = school.favorites[0]
        state.openFavorite(favorite)

        state.removeFavorite(favorite)

        XCTAssertTrue(school.favoriteTabs.isEmpty)
        XCTAssertNil(state.selectedTab)
    }

    func testChangingProfileKeepsFavoritesAndReloadsTheirTabs() throws {
        let (state, school, _, work) = makeState()
        add("Classroom", to: state)
        state.openFavorite(school.favorites[0])
        let tab = try XCTUnwrap(state.selectedTab)
        let workProfile = state.profile(for: work)

        state.setProfile(workProfile, for: school)

        XCTAssertEqual(titles(school), ["Classroom"], "A space keeps its favorites when its profile changes")
        XCTAssertTrue(work.favorites.isEmpty, "Sharing a profile doesn't share favorites")
        XCTAssertEqual(state.profile(containing: tab)?.id, workProfile.id)
    }

    func testDeletingASpaceDropsOnlyItsFavorites() {
        let (state, school, personal, _) = makeState()
        add("Classroom", to: state)
        state.selectSpace(personal)
        add("YouTube", to: state)

        state.deleteSpace(school)

        XCTAssertNil(state.favorite(withID: school.favorites[0].id))
        XCTAssertEqual(titles(state), ["YouTube"])
    }

    // MARK: Persistence

    func testEverySpaceKeepsItsFavoritesAcrossARestart() throws {
        let (state, school, personal, work) = makeState()
        for title in ["Classroom", "Toddle", "Docs"] { add(title, to: state) }
        state.selectSpace(personal)
        for title in ["YouTube", "Gmail", "Spotify"] { add(title, to: state) }
        state.moveFavorite(personal.favorites[2], before: personal.favorites[0])

        let data = try JSONEncoder().encode(state.sessionRecord)
        let restarted = BrowserState(session: try JSONDecoder().decode(SessionRecord.self, from: data))
        let spaces = Dictionary(uniqueKeysWithValues: restarted.spaces.map { ($0.id, $0) })

        XCTAssertEqual(titles(try XCTUnwrap(spaces[school.id])), ["Classroom", "Toddle", "Docs"])
        XCTAssertEqual(titles(try XCTUnwrap(spaces[personal.id])), ["Spotify", "YouTube", "Gmail"])
        XCTAssertEqual(try XCTUnwrap(spaces[work.id]).favorites.count, 0)
        XCTAssertEqual(titles(restarted), ["Spotify", "YouTube", "Gmail"], "Personal was the selected space")
        XCTAssertEqual(restarted.sessionRecord.favorites, [], "Only an empty legacy list is written, for older builds")
    }

    func testGlobalFavoritesFromOlderSessionsMoveIntoTheSelectedSpaceOnly() throws {
        let school = UUID()
        let personal = UUID()
        let legacy = """
        {"version":2,"sidebarVisible":true,"selectedSpaceID":"\(personal.uuidString)",
         "favorites":[{"id":"\(UUID().uuidString)","title":"YouTube","url":"https://youtube.com/"},
                      {"id":"\(UUID().uuidString)","title":"Gmail","url":"https://mail.google.com/"}],
         "profiles":[{"id":"\(UUID().uuidString)","name":"Default"}],
         "spaces":[
          {"id":"\(school.uuidString)","name":"School","colorHex":"#7C5CFF","icon":"atom","pinned":[],"tabs":[]},
          {"id":"\(personal.uuidString)","name":"Personal","colorHex":"#2EB8E6","icon":"leaf.fill","pinned":[],"tabs":[]}
        ]}
        """
        let session = try JSONDecoder().decode(SessionRecord.self, from: Data(legacy.utf8)).normalized()

        XCTAssertNil(session.favorites)
        XCTAssertEqual(session.spaces.first { $0.id == school }?.favorites ?? [], [], "Not copied into every space")
        XCTAssertEqual(session.spaces.first { $0.id == personal }?.favorites?.map(\.title), ["YouTube", "Gmail"])
        XCTAssertEqual(session.version, SessionRecord.currentVersion)
    }

    func testManySpacesWithManyFavoritesStayApart() {
        var records: [SpaceRecord] = []
        let profile = UUID()
        for index in 0..<8 {
            records.append(SpaceRecord(id: UUID(), name: "Space \(index)", colorHex: Space.palette[0],
                                       icon: Space.icons[index], profileID: profile, pinned: [], tabs: []))
        }
        let state = BrowserState(session: SessionRecord(version: SessionRecord.currentVersion,
                                                        profiles: [ProfileRecord(id: profile, name: "Default")],
                                                        spaces: records, selectedSpaceID: records[0].id,
                                                        sidebarVisible: true))
        for (s, space) in state.spaces.enumerated() {
            state.selectSpace(space)
            for f in 0..<40 {
                state.addFavorite(Bookmark(title: "s\(s)-f\(f)", url: url("s\(s)f\(f).example")), at: nil)
            }
        }
        for _ in 0..<3 {
            for (s, space) in state.spaces.enumerated().reversed() {
                state.selectSpace(space)
                XCTAssertEqual(state.favorites.count, 40)
                XCTAssertTrue(state.favorites.allSatisfy { $0.title.hasPrefix("s\(s)-") },
                              "Space \(s) shows another space's favorites")
            }
        }
    }
}
