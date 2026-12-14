import XCTest
@testable import ArcX

/// Import from Dia, with fixture files made here. No real browser data is read.
final class DiaImportTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("arcx-dia-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeProfile(_ name: String, displayName: String? = nil) throws -> URL {
        let folder = root.appendingPathComponent("Dia/User Data/\(name)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let displayName {
            let preferences = try JSONSerialization.data(withJSONObject: ["profile": ["name": displayName]])
            try preferences.write(to: folder.appendingPathComponent("Preferences"))
        }
        return folder
    }

    /// Chromium time: microseconds since 1601-01-01.
    private func chromeTime(_ date: Date) -> Int64 {
        Int64((date.timeIntervalSince1970 + 11_644_473_600) * 1_000_000)
    }

    private func makeHistory(in profile: URL) throws -> URL {
        let file = profile.appendingPathComponent("History")
        XCTAssertTrue(FileManager.default.createFile(atPath: file.path, contents: Data()))
        let database = try SQLiteDatabase(path: file.path)
        let older = chromeTime(Date(timeIntervalSince1970: 1_700_000_000))
        let newer = chromeTime(Date(timeIntervalSince1970: 1_710_000_000))
        try database.query("CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, last_visit_time INTEGER, hidden INTEGER DEFAULT 0)") { _ in }
        try database.query("INSERT INTO urls (url, title, last_visit_time, hidden) VALUES ('https://example.com/old', 'Old', \(older), 0)") { _ in }
        try database.query("INSERT INTO urls (url, title, last_visit_time, hidden) VALUES ('https://example.com/new', 'New', \(newer), 0)") { _ in }
        try database.query("INSERT INTO urls (url, title, last_visit_time, hidden) VALUES ('https://example.com/hidden', 'Hidden', \(newer), 1)") { _ in }
        try database.query("INSERT INTO urls (url, title, last_visit_time, hidden) VALUES ('chrome://settings', 'Settings', \(newer), 0)") { _ in }
        return file
    }

    // MARK: Folder

    func testMissingFolderIsAnError() {
        let missing = root.appendingPathComponent("Nope", isDirectory: true)
        XCTAssertEqual(DiaImporter.inspect(folder: missing), .failure(.missing))
        XCTAssertNotNil(DiaImporter.FolderError.missing.errorDescription)
    }

    func testFolderWithoutProfilesIsNotDia() throws {
        let empty = root.appendingPathComponent("Empty", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        XCTAssertEqual(DiaImporter.inspect(folder: empty), .failure(.notDia))
    }

    func testProfilesAreListedWithTheirNames() throws {
        _ = try makeProfile("Default", displayName: "Personal")
        _ = try makeProfile("Profile 1")
        guard case .success(let profiles) = DiaImporter.inspect(folder: root.appendingPathComponent("Dia")) else {
            return XCTFail("Expected the fixture to look like a Dia folder")
        }
        XCTAssertEqual(profiles.map(\.folder), ["Default", "Profile 1"])
        XCTAssertEqual(profiles.map(\.displayName), ["Personal", "Profile 1"])
    }

    // MARK: Bookmarks

    func testBookmarksAreParsedWithFolders() throws {
        let profile = try makeProfile("Default")
        let json: [String: Any] = [
            "roots": [
                "bookmark_bar": [
                    "type": "folder", "name": "Bookmarks bar",
                    "children": [
                        ["type": "url", "name": "Example", "url": "https://example.com/"],
                        ["type": "folder", "name": "Reading", "children": [
                            ["type": "url", "name": "Article", "url": "https://example.org/article"],
                        ]],
                    ],
                ],
                "other": ["type": "folder", "name": "Other", "children": []],
            ],
        ]
        let file = profile.appendingPathComponent("Bookmarks")
        try JSONSerialization.data(withJSONObject: json).write(to: file)

        let bookmarks = try ChromiumProfileData.readBookmarks(at: file)
        XCTAssertEqual(bookmarks.map(\.title), ["Example", "Article"])
        XCTAssertEqual(bookmarks.map(\.url.absoluteString), ["https://example.com/", "https://example.org/article"])
        XCTAssertNil(bookmarks[0].folder)
        XCTAssertEqual(bookmarks[1].folder, "Reading")
    }

    func testMalformedBookmarksThrow() throws {
        let profile = try makeProfile("Default")
        let file = profile.appendingPathComponent("Bookmarks")
        try Data("{\"not\": \"bookmarks\"}".utf8).write(to: file)
        XCTAssertThrowsError(try ChromiumProfileData.readBookmarks(at: file))
    }

    // MARK: History

    func testHistoryIsReadNewestFirstWithoutHiddenOrInternalPages() throws {
        let profile = try makeProfile("Default")
        let file = try makeHistory(in: profile)
        let entries = try ChromiumProfileData.readHistory(at: file)
        XCTAssertEqual(entries.map(\.url.absoluteString), ["https://example.com/new", "https://example.com/old"])
        XCTAssertEqual(entries.first?.title, "New")
        XCTAssertEqual(entries.first?.date.timeIntervalSince1970 ?? 0, 1_710_000_000, accuracy: 1)
    }

    func testHistoryIsReadFromATemporaryCopy() throws {
        let profile = try makeProfile("Default")
        let file = try makeHistory(in: profile)
        let original = try Data(contentsOf: file)

        let copy = try ChromiumFiles.copyDatabase(file)
        defer { try? FileManager.default.removeItem(at: copy.directory) }
        XCTAssertNotEqual(copy.file.standardizedFileURL, file.standardizedFileURL)
        XCTAssertTrue(copy.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        XCTAssertEqual(try Data(contentsOf: copy.file), original)

        // Reading leaves the original untouched and cleans up its copy.
        let leftoversBefore = try importCopies()
        _ = try ChromiumProfileData.readHistory(at: file)
        XCTAssertEqual(try Data(contentsOf: file), original)
        XCTAssertEqual(try importCopies(), leftoversBefore)
    }

    private func importCopies() throws -> Set<String> {
        let names = try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
        return Set(names.filter { $0.hasPrefix("arcx-import-") })
    }
}
