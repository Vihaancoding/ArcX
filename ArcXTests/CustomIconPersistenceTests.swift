import XCTest
@testable import ArcX

/// Custom tab icons must survive every path that serializes a tab: the session file,
/// the closed-tab record used by ⇧⌘T, favorites and the archive.
@MainActor
final class CustomIconPersistenceTests: XCTestCase {
    private func roundTrip<T: Codable>(_ value: T) throws -> T {
        try JSONDecoder().decode(T.self, from: JSONEncoder().encode(value))
    }

    func testSymbolIconAndTintSurviveTabRecord() throws {
        let tab = BrowserTab(url: URL(string: "https://github.com"), title: "GitHub")
        tab.customIcon = "terminal.fill"
        tab.customIconColor = "#3DD68C"

        let restored = BrowserTab(record: try roundTrip(tab.record), pinned: false)

        XCTAssertEqual(restored.customIcon, "terminal.fill")
        XCTAssertEqual(restored.customIconColor, "#3DD68C")
    }

    func testEmojiIconSurvivesSessionWithPinnedAndTodayTabs() throws {
        let pinned = BrowserTab(url: URL(string: "https://mail.example.com"), title: "Mail", isPinned: true, folder: "Work")
        pinned.customIcon = "📬"
        let today = BrowserTab(url: URL(string: "https://news.example.com"), title: "News")
        today.customIcon = "🇯🇵"
        let space = Space(name: "Personal", colorHex: Space.palette[0], icon: "person.fill",
                          profileID: UUID(), pinnedTabs: [pinned], tabs: [today])
        let session = SessionRecord(version: 1, spaces: [space.record], selectedSpaceID: space.id,
                                    favorites: [], sidebarVisible: true)

        let decoded = try roundTrip(session)
        let restored = Space(record: decoded.spaces[0])

        XCTAssertEqual(restored.pinnedTabs.first?.customIcon, "📬")
        XCTAssertEqual(restored.pinnedTabs.first?.folder, "Work")
        XCTAssertEqual(restored.tabs.first?.customIcon, "🇯🇵")
        XCTAssertNil(restored.tabs.first?.customIconColor)
    }

    func testSessionWrittenBeforeCustomIconsStillLoads() throws {
        let legacy = """
        {"id":"\(UUID().uuidString)","url":"https://example.com","title":"Old tab","folder":null}
        """
        let record = try JSONDecoder().decode(TabRecord.self, from: Data(legacy.utf8))
        let tab = BrowserTab(record: record, pinned: false)

        XCTAssertEqual(tab.title, "Old tab")
        XCTAssertNil(tab.customIcon)
        XCTAssertNil(tab.customIconColor)
    }

    func testFavoriteAndArchivedTabKeepIcon() throws {
        let url = URL(string: "https://example.com")!
        let favorite = try roundTrip(Bookmark(title: "Example", url: url, customIcon: "star.fill", customIconColor: "#F5C542"))
        let archived = try roundTrip(ArchivedTab(title: "Example", url: url, spaceName: "Personal", archivedAt: Date(),
                                                 customIcon: "🧪"))

        XCTAssertEqual(favorite.customIcon, "star.fill")
        XCTAssertEqual(favorite.customIconColor, "#F5C542")
        XCTAssertEqual(archived.customIcon, "🧪")
    }

    func testIconSurvivesWriteAndReadFromDisk() throws {
        let tab = BrowserTab(url: URL(string: "https://example.com"), title: "Example")
        tab.customIcon = "airplane"
        tab.customIconColor = "#2EB8E6"
        let space = Space(name: "Travel", colorHex: Space.palette[5], icon: "airplane", profileID: UUID(), tabs: [tab])
        let session = SessionRecord(version: 1, spaces: [space.record], selectedSpaceID: space.id,
                                    favorites: [], sidebarVisible: true)
        // A throwaway file next to session.json, so the real session is never touched.
        let name = "test-\(UUID().uuidString).json"
        defer { try? FileManager.default.removeItem(at: Persistence.directory.appendingPathComponent(name)) }

        Persistence.save(session, to: name, synchronously: true)
        let loaded = try XCTUnwrap(Persistence.load(SessionRecord.self, from: name))
        let restored = Space(record: loaded.spaces[0])

        XCTAssertEqual(restored.tabs.first?.customIcon, "airplane")
        XCTAssertEqual(restored.tabs.first?.customIconColor, "#2EB8E6")
    }
}
