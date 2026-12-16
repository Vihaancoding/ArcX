import XCTest
@testable import Wren

/// Profiles own the website data; spaces point at them. These tests cover first run, the
/// migration of sessions written before profiles existed, and the profile rules in BrowserState.
@MainActor
final class ProfileTests: XCTestCase {
    private func emptySession() -> SessionRecord {
        SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [], sidebarVisible: true)
    }

    /// A state with "Personal" and "Work" spaces sharing the "Default" profile, plus an unused "Spare" profile.
    private func makeState() -> (BrowserState, personal: Space, work: Space, defaultProfile: Profile, spare: Profile) {
        let defaultID = UUID()
        let spareID = UUID()
        let personal = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: "person.fill",
                                   profileID: defaultID, pinned: [], tabs: [])
        let work = SpaceRecord(id: UUID(), name: "Work", colorHex: Space.palette[5], icon: "briefcase.fill",
                               profileID: defaultID, pinned: [], tabs: [])
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: defaultID, name: "Default"),
                                               ProfileRecord(id: spareID, name: "Spare")],
                                    spaces: [personal, work], selectedSpaceID: personal.id,
                                    favorites: [], sidebarVisible: true)
        let state = BrowserState(session: session)
        return (state, state.spaces[0], state.spaces[1], state.profiles[0], state.profiles[1])
    }

    func testFirstRunCreatesDefaultProfileAndSpace() {
        let session = emptySession().normalized()

        XCTAssertEqual(session.profiles?.count, 1)
        XCTAssertEqual(session.profiles?.first?.name, "Default")
        XCTAssertEqual(session.spaces.count, 1)
        XCTAssertEqual(session.spaces.first?.profileID, session.profiles?.first?.id)
        XCTAssertEqual(session.selectedSpaceID, session.spaces.first?.id)
    }

    func testVersion1SpacesKeepTheirWebsiteDataAsProfiles() throws {
        let personalStore = UUID()
        let workStore = UUID()
        let legacy = """
        {"version":1,"favorites":[],"sidebarVisible":true,"spaces":[
          {"id":"\(UUID().uuidString)","name":"Personal","colorHex":"#7C5CFF","icon":"person.fill",
           "dataStoreID":"\(personalStore.uuidString)","arcProfile":"Default","pinned":[],"tabs":[]},
          {"id":"\(UUID().uuidString)","name":"Work","colorHex":"#2EB8E6","icon":"briefcase.fill",
           "dataStoreID":"\(workStore.uuidString)","pinned":[],"tabs":[]}
        ]}
        """
        let session = try JSONDecoder().decode(SessionRecord.self, from: Data(legacy.utf8)).normalized()
        let profiles = try XCTUnwrap(session.profiles)

        // The profile's id is the old space's data store id, so existing logins carry over.
        XCTAssertEqual(profiles.map(\.id), [personalStore, workStore])
        XCTAssertEqual(profiles.map(\.name), ["Personal", "Work"])
        XCTAssertEqual(profiles.first?.arcProfile, "Default")
        XCTAssertEqual(session.spaces.map(\.profileID), [personalStore, workStore])
        XCTAssertTrue(session.spaces.allSatisfy { $0.dataStoreID == nil })
        XCTAssertEqual(session.version, SessionRecord.currentVersion)
    }

    func testSpaceWithMissingProfileFallsBackToFirstProfile() {
        var session = emptySession()
        let profile = ProfileRecord(id: UUID(), name: "Default")
        session.profiles = [profile]
        session.spaces = [SpaceRecord(id: UUID(), name: "Orphan", colorHex: Space.palette[0], icon: "star.fill",
                                      profileID: UUID(), pinned: [], tabs: [])]

        XCTAssertEqual(session.normalized().spaces.first?.profileID, profile.id)
    }

    func testProfilesAndSpacesSurviveSaveAndLoad() throws {
        let (state, personal, _, _, spare) = makeState()
        state.setProfile(spare, for: personal)
        let session = SessionRecord(version: SessionRecord.currentVersion, profiles: state.profiles.map { $0.record },
                                    spaces: state.spaces.map { $0.record }, selectedSpaceID: state.selectedSpaceID,
                                    favorites: [], sidebarVisible: true)

        let restored = BrowserState(session: try JSONDecoder().decode(SessionRecord.self, from: JSONEncoder().encode(session)))

        XCTAssertEqual(restored.profiles.map { $0.name }, ["Default", "Spare"])
        XCTAssertEqual(restored.spaces.first?.profileID, spare.id)
    }

    func testSwitchingSpaceSwitchesProfile() {
        let (state, _, work, defaultProfile, spare) = makeState()
        state.setProfile(spare, for: work)
        XCTAssertEqual(state.currentProfile?.id, defaultProfile.id)

        state.selectSpace(work)

        XCTAssertEqual(state.currentProfile?.id, spare.id)
    }

    func testChangingProfileUnloadsTabsAndForgetsSessionState() {
        let (state, _, work, _, spare) = makeState()
        let tab = BrowserTab(url: URL(string: "https://example.com"), title: "Example")
        tab.savedInteractionState = Data([1, 2, 3])
        work.tabs = [tab]

        state.setProfile(spare, for: work)

        XCTAssertEqual(work.profileID, spare.id)
        XCTAssertNil(tab.savedInteractionState)
        XCTAssertTrue(tab.isAsleep)
        XCTAssertEqual(tab.url, URL(string: "https://example.com"))
    }

    func testProfileInUseCannotBeDeleted() {
        let (state, personal, work, defaultProfile, spare) = makeState()
        XCTAssertFalse(state.canDeleteProfile(defaultProfile))

        state.deleteProfile(defaultProfile)
        XCTAssertEqual(state.profiles.count, 2)

        // Once both spaces move away, the profile can go.
        state.setProfile(spare, for: personal)
        state.setProfile(spare, for: work)
        XCTAssertTrue(state.canDeleteProfile(defaultProfile))
        state.deleteProfile(defaultProfile)
        XCTAssertEqual(state.profiles.map(\.id), [spare.id])

        // The last profile always stays.
        XCTAssertFalse(state.canDeleteProfile(spare))
    }

    func testDeletingSpaceKeepsItsProfile() {
        let (state, _, work, _, spare) = makeState()
        state.setProfile(spare, for: work)

        state.deleteSpace(work)

        XCTAssertNotNil(state.profile(withID: spare.id))
        XCTAssertTrue(state.canDeleteProfile(spare))
    }

    func testCreateAndRenameProfile() {
        let (state, _, _, _, _) = makeState()
        let profile = state.addProfile(name: "  School ")
        XCTAssertEqual(profile.name, "School")

        state.renameProfile(profile, to: "University")
        XCTAssertEqual(state.profile(withID: profile.id)?.name, "University")

        state.renameProfile(profile, to: "   ")
        XCTAssertEqual(profile.name, "University")
    }

    func testHistoryIsPerProfile() {
        let (state, personal, work, defaultProfile, spare) = makeState()
        state.setProfile(spare, for: work)
        let personalTab = BrowserTab(url: URL(string: "https://a.example"), title: "A")
        let workTab = BrowserTab(url: URL(string: "https://b.example"), title: "B")
        personal.tabs = [personalTab]
        work.tabs = [workTab]

        state.recordHistory(url: URL(string: "https://a.example")!, title: "A", in: personalTab)
        state.recordHistory(url: URL(string: "https://b.example")!, title: "B", in: workTab)

        XCTAssertEqual(state.currentProfile?.id, defaultProfile.id)
        XCTAssertEqual(state.history.map(\.title), ["A"])
        state.selectSpace(work)
        XCTAssertEqual(state.history.map(\.title), ["B"])

        state.clearHistory()
        XCTAssertTrue(state.history.isEmpty)
        state.selectSpace(personal)
        XCTAssertEqual(state.history.map(\.title), ["A"])
    }

    func testRemoveSelectedHistoryEntries() {
        let (state, personal, _, _, _) = makeState()
        let tab = BrowserTab(url: URL(string: "https://a.example"), title: "A")
        personal.tabs = [tab]

        for name in ["a", "b", "c"] {
            state.recordHistory(url: URL(string: "https://\(name).example")!, title: name.uppercased(), in: tab)
        }
        XCTAssertEqual(state.history.map(\.title), ["A", "B", "C"])

        let ids = Set(state.history.filter { $0.title != "B" }.map(\.id))
        state.removeHistory(ids: ids)
        XCTAssertEqual(state.history.map(\.title), ["B"])

        state.removeHistory(ids: [])
        XCTAssertEqual(state.history.map(\.title), ["B"])
    }

    // MARK: Arc import mapping

    func testMigratedSpacesFromOneArcProfileAllReceiveCookies() {
        var session = emptySession()
        session.profiles = [ProfileRecord(id: UUID(), name: "Personal", arcProfile: "Default"),
                            ProfileRecord(id: UUID(), name: "Work", arcProfile: "Default")]
        let state = BrowserState(session: session)

        XCTAssertEqual(state.dataStores(forArcProfile: "Default").count, 2)
    }

    func testLookupDoesNotClaimArcProfile() {
        let (state, personal, _, defaultProfile, _) = makeState()
        XCTAssertTrue(state.profile(forArcProfile: "Default", creating: false) === defaultProfile)
        XCTAssertNil(defaultProfile.arcProfile, "A lookup must not record a mapping")
        XCTAssertNil(state.profile(forArcProfile: "Profile 1", creating: false))

        // A merged space's profile adopts the Arc profile, so its cookies have a destination.
        state.adoptArcProfile("Profile 1", for: state.profile(for: personal))
        XCTAssertEqual(state.dataStores(forArcProfile: "Profile 1").count, 1)
    }
}
