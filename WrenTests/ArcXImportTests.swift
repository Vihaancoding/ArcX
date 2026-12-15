import XCTest
@testable import Wren

/// Import from ArcX, with fixture files made here. No real browser data is read.
@MainActor
final class ArcXImportTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("wren-arcx-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func state() -> BrowserState {
        let profileID = UUID()
        let space = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: "house.fill",
                                profileID: profileID, pinned: [], tabs: [], favorites: [])
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: profileID, name: "Default")],
                                    spaces: [space], selectedSpaceID: space.id, favorites: [], sidebarVisible: true)
        return BrowserState(session: session)
    }

    private func write<T: Encodable>(_ value: T, _ name: String) throws {
        try JSONEncoder().encode(value).write(to: root.appendingPathComponent(name))
    }

    private func writeFixture() throws {
        let work = ProfileRecord(id: UUID(), name: "Work")
        let tab = TabRecord(id: UUID(), url: URL(string: "https://example.com/a"), title: "A")
        let pinned = TabRecord(id: UUID(), url: URL(string: "https://example.com/pin"), title: "Pin")
        let space = SpaceRecord(id: UUID(), name: "Office", colorHex: "#336699", icon: "briefcase.fill",
                                profileID: work.id, pinned: [pinned], tabs: [tab],
                                favorites: [Bookmark(title: "Fav", url: URL(string: "https://example.com/fav")!)])
        try write(SessionRecord(version: SessionRecord.currentVersion, profiles: [work], spaces: [space],
                                selectedSpaceID: space.id, favorites: nil, sidebarVisible: true), Persistence.sessionFile)
        try write([Bookmark(title: "Mark", url: URL(string: "https://example.com/mark")!)], Persistence.bookmarksFile)
        try write([HistoryEntry(url: URL(string: "https://example.com/h")!, title: "H", date: Date(timeIntervalSince1970: 1_700_000_000),
                                profileID: work.id)], Persistence.historyFile)
    }

    func testNotAnArcXFolderIsRefused() {
        XCTAssertEqual(ArcXImporter.read(folder: root).failureValue, .notArcX)
        XCTAssertEqual(ArcXImporter.read(folder: root.appendingPathComponent("nope")).failureValue, .missing)
    }

    func testImportBringsSpacesBookmarksAndHistoryAcross() throws {
        try writeFixture()
        guard case .success(let payload) = ArcXImporter.read(folder: root) else { return XCTFail("fixture not read") }
        let state = state()
        let importer = ArcXImporter()
        importer.apply(payload, to: state)

        let office = try XCTUnwrap(state.spaces.first { $0.name == "Office" })
        XCTAssertEqual(office.pinnedTabs.count, 1)
        XCTAssertEqual(office.tabs.count, 1)
        XCTAssertEqual(office.favorites.count, 1)
        XCTAssertTrue(state.profiles.contains { $0.name == "Work" })
        XCTAssertEqual(state.profiles.first { $0.name == "Work" }?.id, office.profileID)
        XCTAssertEqual(state.bookmarks.count, 1)
    }

    func testImportingTwiceDoesNotDuplicate() throws {
        try writeFixture()
        guard case .success(let payload) = ArcXImporter.read(folder: root) else { return XCTFail("fixture not read") }
        let state = state()
        let importer = ArcXImporter()
        importer.apply(payload, to: state)
        importer.apply(payload, to: state)

        let office = state.spaces.filter { $0.name == "Office" }
        XCTAssertEqual(office.count, 1)
        XCTAssertEqual(office.first?.tabs.count, 1)
        XCTAssertEqual(office.first?.pinnedTabs.count, 1)
        XCTAssertEqual(state.bookmarks.count, 1)
    }
}

private extension Result {
    var failureValue: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
