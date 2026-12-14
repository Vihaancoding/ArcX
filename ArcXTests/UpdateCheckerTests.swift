import XCTest
@testable import ArcX

/// Update checks: version comparison, release decoding and asset choice, the 24-hour throttle,
/// "Skip This Version", checksum verification and placing the download. Every request goes to a
/// fake transport that returns fixtures; nothing touches the network, the real preferences or the
/// real Downloads folder.
@MainActor
final class UpdateCheckerTests: XCTestCase {
    // MARK: Helpers

    private func makeDefaults() -> UserDefaults {
        let name = "local.arcx.tests.updates"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// An empty folder that is removed after the test.
    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ArcXUpdateTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func contents(of directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).sorted()
    }

    private static let base = "https://github.com/Vihaancoding/ArcX/releases"

    private func asset(_ name: String, tag: String = "v1.0.2", size: Int = 1234,
                       base: String = UpdateCheckerTests.base) -> String {
        """
        {"name": "\(name)", "browser_download_url": "\(base)/download/\(tag)/\(name)", "size": \(size), "content_type": "application/octet-stream", "download_count": 3}
        """
    }

    /// A `releases/latest` response shaped like GitHub's.
    private func releaseJSON(tag: String = "v1.0.2", prerelease: Bool = false, draft: Bool = false,
                             body: String = "Faster tabs.", assets: [String]? = nil) -> Data {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let list = assets ?? [asset("ArcX-\(version).dmg", tag: tag, size: 52_000_000),
                              asset("ArcX-\(version).dmg.sha256", tag: tag, size: 81)]
        let escapedBody = body
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
        let json = """
        {
          "url": "https://api.github.com/repos/Vihaancoding/ArcX/releases/1",
          "html_url": "\(Self.base)/tag/\(tag)",
          "id": 1,
          "tag_name": "\(tag)",
          "name": "ArcX \(version)",
          "draft": \(draft),
          "prerelease": \(prerelease),
          "published_at": "2026-12-01T10:00:00Z",
          "body": "\(escapedBody)",
          "assets": [\(list.joined(separator: ","))]
        }
        """
        return Data(json.utf8)
    }

    private func decode(_ data: Data) throws -> GitHubRelease {
        try JSONDecoder().decode(GitHubRelease.self, from: data)
    }

    /// Answers requests from fixtures and records them.
    private final class FakeNetwork {
        var responses: [URL: Data] = [:]
        var fetchError: Error?
        var requests: [URLRequest] = []
        var imageBytes = Data("not really a disk image".utf8)
        var downloads = 0

        var transport: UpdateTransport {
            UpdateTransport(
                fetch: { [self] request in
                    requests.append(request)
                    if let fetchError { throw fetchError }
                    guard let url = request.url, let data = responses[url] else { throw UpdateError.http(404) }
                    return data
                },
                download: { [self] request, _, progress in
                    requests.append(request)
                    downloads += 1
                    progress(0.5)
                    progress(1)
                    let file = FileManager.default.temporaryDirectory
                        .appendingPathComponent("ArcXUpdateTests-\(UUID().uuidString).download")
                    try imageBytes.write(to: file)
                    return file
                })
        }
    }

    private final class OpenedFiles {
        var urls: [URL] = []
    }

    private func makeController(version: String = "1.0.1", network: FakeNetwork,
                                defaults: UserDefaults? = nil, downloads: URL? = nil,
                                opened: OpenedFiles = OpenedFiles()) -> UpdateController {
        UpdateController(defaults: defaults ?? makeDefaults(), currentVersion: version,
                         transport: network.transport,
                         downloadsDirectory: { downloads },
                         openFile: { url in opened.urls.append(url) })
    }

    private func waitForDownload(_ controller: UpdateController) async throws {
        for _ in 0..<500 {
            switch controller.phase {
            case .opened, .failed: return
            default: try await Task.sleep(for: .milliseconds(10))
            }
        }
        XCTFail("The download never finished (phase \(controller.phase))")
    }

    private func sha256(_ data: Data) throws -> String {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ArcXUpdateTests-\(UUID().uuidString)")
        try data.write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        return try UpdateChecksum.sha256(of: file)
    }

    // MARK: Versions

    func testVersionComparisonTable() {
        let cases: [(candidate: String, current: String, newer: Bool)] = [
            ("1.0.10", "1.0.9", true),
            ("1.0.9", "1.0.10", false),
            ("v1.0.2", "1.0.1", true),
            ("V1.0.2", "1.0.2", false),
            (" v1.0.3 ", "1.0.2", true),
            ("1.0.2", "1.0.2", false),
            ("1.0.1", "1.0.2", false),
            ("1.0", "1.0.0", false),
            ("1.0.0", "1.0", false),
            ("1.0.1", "1.0", true),
            ("1.1", "1.0.9", true),
            ("2", "1.9.9", true),
            ("1.0.0.1", "1.0", true),
            ("1.0", "1.0.0.1", false),
            ("garbage", "1.0", false),
            ("", "1.0", false),
            ("v", "1.0", false),
            ("1.0.x", "1.0", false),
            ("1..2", "1.0", false),
            ("1.0.", "1.0", false),
            ("-1.0", "1.0", false),
            ("1.0.99999999999999999999999", "1.0", false),
            ("1.0.3", "nonsense", false),
            ("1.0.2-beta", "1.0.2", false),
            ("1.0.2", "1.0.2-beta", true),
            ("1.0.3-rc.1", "1.0.2", true),
            ("1.0.2+42", "1.0.2", false),
        ]
        for item in cases {
            XCTAssertEqual(AppVersion.isNewer(item.candidate, than: item.current), item.newer,
                           "\(item.candidate) vs \(item.current)")
        }
    }

    func testVersionParsing() {
        XCTAssertEqual(AppVersion("v1.0.10")?.components, [1, 0, 10])
        XCTAssertEqual(AppVersion("1.0"), AppVersion("1.0.0"))
        XCTAssertEqual(AppVersion("v1.2.3")?.description, "1.2.3")
        XCTAssertEqual(AppVersion("1.2.3-beta")?.isPrerelease, true)
        XCTAssertEqual(AppVersion("1.2.3+7")?.isPrerelease, false)
        XCTAssertNil(AppVersion("one.two"))
        XCTAssertNil(AppVersion("1.0 beta"))
    }

    // MARK: Releases

    func testDecodesReleaseFixtureAndPicksAssets() throws {
        let release = try decode(releaseJSON())
        XCTAssertEqual(release.tagName, "v1.0.2")
        XCTAssertEqual(release.name, "ArcX 1.0.2")
        XCTAssertEqual(release.body, "Faster tabs.")
        XCTAssertEqual(release.htmlURL, URL(string: "\(Self.base)/tag/v1.0.2"))
        XCTAssertFalse(release.prerelease)
        XCTAssertFalse(release.draft)
        XCTAssertEqual(release.assets.map(\.name), ["ArcX-1.0.2.dmg", "ArcX-1.0.2.dmg.sha256"])
        XCTAssertEqual(release.assets.first?.size, 52_000_000)

        let info = try XCTUnwrap(UpdateDecision.update(from: release, currentVersion: "1.0.1"))
        XCTAssertEqual(info.version, "1.0.2")
        XCTAssertEqual(info.dmg?.name, "ArcX-1.0.2.dmg")
        XCTAssertEqual(info.checksum?.name, "ArcX-1.0.2.dmg.sha256")
        XCTAssertEqual(info.releaseURL, URL(string: "\(Self.base)/tag/v1.0.2"))
        XCTAssertEqual(info.notes, "Faster tabs.")
        XCTAssertTrue(info.canDownload)
    }

    func testPrefersTheVersionedDiskImageAndItsOwnChecksum() throws {
        let release = try decode(releaseJSON(assets: [
            asset("Source.zip"),
            asset("Other.dmg"),
            asset("Other.dmg.sha256"),
            asset("ArcX-1.0.2.dmg"),
            asset("ArcX-1.0.2.dmg.sha256"),
        ]))
        let info = try XCTUnwrap(UpdateDecision.update(from: release, currentVersion: "1.0.0"))
        XCTAssertEqual(info.dmg?.name, "ArcX-1.0.2.dmg")
        XCTAssertEqual(info.checksum?.name, "ArcX-1.0.2.dmg.sha256")
    }

    func testReleaseWithoutChecksumIsOfferedButNotDownloaded() throws {
        let release = try decode(releaseJSON(assets: [asset("ArcX-1.0.2.dmg")]))
        let info = try XCTUnwrap(UpdateDecision.update(from: release, currentVersion: "1.0.1"))
        XCTAssertNotNil(info.dmg)
        XCTAssertNil(info.checksum)
        XCTAssertFalse(info.canDownload)
    }

    func testAssetsOutsideThisRepositoryAreIgnored() throws {
        let release = try decode(releaseJSON(assets: [
            asset("ArcX-1.0.2.dmg", base: "https://example.com/Vihaancoding/ArcX/releases"),
            asset("ArcX-1.0.2.dmg.sha256", base: "https://example.com/Vihaancoding/ArcX/releases"),
            asset("Fake.dmg", base: "http://github.com/Vihaancoding/ArcX/releases"),
            asset("Other.dmg", base: "https://github.com/someone/else/releases"),
        ]))
        let info = try XCTUnwrap(UpdateDecision.update(from: release, currentVersion: "1.0.1"))
        XCTAssertNil(info.dmg)
        XCTAssertFalse(info.canDownload)
    }

    func testPrereleasesAndDraftsAreIgnored() throws {
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(prerelease: true)), currentVersion: "1.0.1"))
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(draft: true)), currentVersion: "1.0.1"))
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(tag: "v1.0.2-beta.1")), currentVersion: "1.0.1"))
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(tag: "nightly")), currentVersion: "1.0.1"))
    }

    func testSameOrOlderReleaseIsNoUpdate() throws {
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(tag: "v1.0.1")), currentVersion: "1.0.1"))
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(tag: "v1.0.0")), currentVersion: "1.0.1"))
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(tag: "v1.0")), currentVersion: "1.0.0"))
        XCTAssertNil(UpdateDecision.update(from: try decode(releaseJSON(tag: "v1.0.2")), currentVersion: "garbage"))
    }

    func testCheckWithSameOrOlderLatestReportsUpToDate() async throws {
        for tag in ["v1.0.1", "v1.0.0"] {
            let network = FakeNetwork()
            network.responses[UpdateRequests.latestReleaseURL] = releaseJSON(tag: tag)
            let controller = makeController(version: "1.0.1", network: network)
            let outcome = await controller.check(.manual)
            XCTAssertEqual(outcome, .upToDate, tag)
            XCTAssertEqual(controller.checkStatus, .upToDate)
            XCTAssertNil(controller.available)
            XCTAssertFalse(controller.cardRequested)
        }
    }

    func testReleaseNotesBecomeShortPlainText() {
        let body = "## What's new\r\n\r\n- **Faster** tabs\n- <b>Bold</b> claims\n* [Docs](https://example.com) moved\n> Quote\n- five\n- six"
        let notes = UpdateDecision.excerpt(body)
        XCTAssertEqual(notes, "What's new\nFaster tabs\nBold claims\nDocs moved")
        for marker in ["<", ">", "**", "](", "#", "\r"] {
            XCTAssertFalse(notes.contains(marker), "\(marker) left in the notes")
        }

        let long = String(repeating: "word ", count: 400)
        let capped = UpdateDecision.excerpt(long)
        XCTAssertLessThanOrEqual(capped.count, UpdateDecision.maxNoteCharacters)
        XCTAssertTrue(capped.hasSuffix("…"))
        XCTAssertEqual(UpdateDecision.excerpt(nil), "")
        XCTAssertEqual(UpdateDecision.excerpt("\u{7}\n\n"), "")
    }

    // MARK: Requests

    func testCheckSendsOnlyGenericHeaders() async throws {
        let network = FakeNetwork()
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON()
        let controller = makeController(network: network)
        _ = await controller.check(.manual)
        let request = try XCTUnwrap(network.requests.first)
        XCTAssertEqual(request.url, URL(string: "https://api.github.com/repos/Vihaancoding/ArcX/releases/latest"))
        XCTAssertEqual(request.httpMethod ?? "GET", "GET")
        XCTAssertEqual(request.allHTTPHeaderFields ?? [:],
                       ["User-Agent": "ArcX", "Accept": "application/vnd.github+json"])
        XCTAssertFalse(request.httpShouldHandleCookies)
        XCTAssertNil(request.httpBody)
    }

    func testFailedCheckReportsTheError() async {
        let network = FakeNetwork()
        network.fetchError = UpdateError.http(403)
        let controller = makeController(network: network)
        let outcome = await controller.check(.manual)
        guard case .failed(let message) = outcome else { return XCTFail("Expected a failure, got \(outcome)") }
        XCTAssertTrue(message.contains("limit"), message)
        XCTAssertEqual(controller.checkStatus, .failed(message))
        XCTAssertFalse(controller.cardRequested)
    }

    // MARK: Throttling and skipping

    func testAutomaticChecksAreThrottledToOncePerDay() async {
        let defaults = makeDefaults()
        let preferences = UpdatePreferences(defaults: defaults)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(preferences.checksAutomatically, "on by default")
        XCTAssertTrue(preferences.isAutomaticCheckDue(now: start), "never checked")

        let network = FakeNetwork()
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON(tag: "v1.0.1")
        let controller = makeController(version: "1.0.1", network: network, defaults: defaults)

        let first = await controller.check(.automatic, now: start)
        XCTAssertEqual(first, .upToDate)
        XCTAssertEqual(network.requests.count, 1)
        XCTAssertEqual(preferences.lastCheck, start)

        let soon = await controller.check(.automatic, now: start.addingTimeInterval(23 * 3600))
        XCTAssertEqual(soon, .notDue)
        XCTAssertEqual(network.requests.count, 1, "no request within 24 hours")

        let manual = await controller.check(.manual, now: start.addingTimeInterval(23 * 3600 + 60))
        XCTAssertEqual(manual, .upToDate, "a manual check always runs")
        XCTAssertEqual(network.requests.count, 2)

        let nextDay = start.addingTimeInterval(23 * 3600 + 60 + UpdatePreferences.interval)
        let later = await controller.check(.automatic, now: nextDay)
        XCTAssertEqual(later, .upToDate)
        XCTAssertEqual(network.requests.count, 3)

        // A clock set back doesn't block checks forever.
        XCTAssertTrue(preferences.isAutomaticCheckDue(now: start))

        // Turned off: never due, and no request.
        preferences.checksAutomatically = false
        XCTAssertFalse(UpdatePreferences(defaults: defaults).checksAutomatically, "persisted")
        let off = await controller.check(.automatic, now: nextDay.addingTimeInterval(3 * UpdatePreferences.interval))
        XCTAssertEqual(off, .notDue)
        XCTAssertEqual(network.requests.count, 3)
    }

    func testFailedAutomaticCheckStillWaitsADay() async {
        let defaults = makeDefaults()
        let network = FakeNetwork()
        network.fetchError = URLError(.notConnectedToInternet)
        let controller = makeController(network: network, defaults: defaults)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let outcome = await controller.check(.automatic, now: now)
        XCTAssertEqual(outcome, .failed("You're offline."))
        XCTAssertFalse(controller.cardRequested, "silent on errors")
        let again = await controller.check(.automatic, now: now.addingTimeInterval(3600))
        XCTAssertEqual(again, .notDue)
        XCTAssertEqual(network.requests.count, 1)
    }

    func testAutomaticCheckRequestsTheCard() async throws {
        let network = FakeNetwork()
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON()
        let controller = makeController(network: network)
        let outcome = await controller.check(.automatic)
        let info = try XCTUnwrap(controller.available)
        XCTAssertEqual(outcome, .available(info))
        XCTAssertEqual(controller.checkStatus, .available("1.0.2"))
        XCTAssertTrue(controller.cardRequested)

        controller.later()
        XCTAssertFalse(controller.cardRequested)
        XCTAssertNil(controller.preferences.skippedVersion, "Later is not Skip")
        controller.showCard()
        XCTAssertTrue(controller.cardRequested)
    }

    func testSkippedVersionIsRememberedAndOnlyThatVersion() async throws {
        let defaults = makeDefaults()
        let network = FakeNetwork()
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON(tag: "v1.0.2")
        let controller = makeController(network: network, defaults: defaults)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        _ = await controller.check(.automatic, now: start)
        controller.skipThisVersion()
        XCTAssertFalse(controller.cardRequested)
        XCTAssertEqual(UpdatePreferences(defaults: defaults).skippedVersion, "1.0.2", "persisted")

        // A new controller on the same defaults (a relaunch) stays quiet about 1.0.2…
        let relaunched = makeController(network: network, defaults: defaults)
        let skipped = await relaunched.check(.automatic, now: start.addingTimeInterval(2 * UpdatePreferences.interval))
        guard case .skipped(let info) = skipped else { return XCTFail("Expected .skipped, got \(skipped)") }
        XCTAssertEqual(info.version, "1.0.2")
        XCTAssertFalse(relaunched.cardRequested)

        // …but a manual check still shows it…
        let manual = await relaunched.check(.manual, now: start.addingTimeInterval(2 * UpdatePreferences.interval + 60))
        XCTAssertEqual(manual, .available(info))
        XCTAssertTrue(relaunched.cardRequested)

        // …and the next version is offered again.
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON(tag: "v1.0.3")
        let newer = makeController(network: network, defaults: defaults)
        let outcome = await newer.check(.automatic, now: start.addingTimeInterval(4 * UpdatePreferences.interval))
        guard case .available(let next) = outcome else { return XCTFail("Expected 1.0.3, got \(outcome)") }
        XCTAssertEqual(next.version, "1.0.3")
        XCTAssertTrue(newer.cardRequested)
    }

    // MARK: Checksums

    func testChecksumFileParsing() {
        let hash = String(repeating: "ab", count: 32)
        XCTAssertEqual(UpdateChecksum.parse(Data("\(hash)  ArcX-1.0.2.dmg\n".utf8)), hash)
        XCTAssertEqual(UpdateChecksum.parse(Data("\(hash.uppercased()) *ArcX-1.0.2.dmg".utf8)), hash)
        XCTAssertEqual(UpdateChecksum.parse(Data(hash.utf8)), hash)
        XCTAssertNil(UpdateChecksum.parse(Data()))
        XCTAssertNil(UpdateChecksum.parse(Data("   \n".utf8)))
        XCTAssertNil(UpdateChecksum.parse(Data("not a checksum".utf8)))
        XCTAssertNil(UpdateChecksum.parse(Data(String(hash.dropLast()).utf8)), "63 characters")
        XCTAssertNil(UpdateChecksum.parse(Data((hash + "a").utf8)), "65 characters")
        XCTAssertNil(UpdateChecksum.parse(Data(String(repeating: "g", count: 64).utf8)), "not hex")
        XCTAssertNil(UpdateChecksum.parse(Data([0xFF, 0xFE, 0x00])), "not text")
    }

    func testSHA256OfAFile() throws {
        XCTAssertEqual(try sha256(Data("abc".utf8)),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testVerifiedDownloadIsPlacedWithoutOverwriting() throws {
        let downloads = try makeTemporaryDirectory()
        let bytes = Data("disk image".utf8)
        let expected = try sha256(bytes)

        func downloaded(_ data: Data) throws -> URL {
            let file = try makeTemporaryDirectory().appendingPathComponent("download")
            try data.write(to: file)
            return file
        }

        let source = try downloaded(bytes)
        let first = try UpdateInstaller.place(source, named: "ArcX-1.0.2.dmg", in: downloads, expectedSHA256: expected)
        XCTAssertEqual(first.lastPathComponent, "ArcX-1.0.2.dmg")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path), "moved, not copied")
        XCTAssertEqual(contents(of: downloads), ["ArcX-1.0.2.dmg"], "no temporary file left behind")

        // The same file again: reused, nothing new.
        let again = try UpdateInstaller.place(try downloaded(bytes), named: "ArcX-1.0.2.dmg", in: downloads,
                                              expectedSHA256: expected.uppercased())
        XCTAssertEqual(again, first)
        XCTAssertEqual(contents(of: downloads), ["ArcX-1.0.2.dmg"])

        // A different file already has the name: it is kept, the download gets " (1)".
        try Data("something else".utf8).write(to: first)
        let third = try UpdateInstaller.place(try downloaded(bytes), named: "ArcX-1.0.2.dmg", in: downloads,
                                              expectedSHA256: expected)
        XCTAssertEqual(third.lastPathComponent, "ArcX-1.0.2 (1).dmg")
        XCTAssertEqual(try Data(contentsOf: first), Data("something else".utf8))
        XCTAssertEqual(try Data(contentsOf: third), bytes)
    }

    func testChecksumMismatchDeletesTheDownload() throws {
        let downloads = try makeTemporaryDirectory()
        let source = try makeTemporaryDirectory().appendingPathComponent("download")
        try Data("tampered".utf8).write(to: source)
        XCTAssertThrowsError(try UpdateInstaller.place(source, named: "ArcX-1.0.2.dmg", in: downloads,
                                                       expectedSHA256: String(repeating: "0", count: 64))) { error in
            XCTAssertEqual(error as? UpdateError, .checksumMismatch)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(contents(of: downloads), [], "nothing left in Downloads")
    }

    func testFileNamesAreSafe() {
        XCTAssertEqual(UpdateInstaller.candidateName("ArcX-1.0.2.dmg", 0), "ArcX-1.0.2.dmg")
        XCTAssertEqual(UpdateInstaller.candidateName("ArcX-1.0.2.dmg", 2), "ArcX-1.0.2 (2).dmg")
        XCTAssertEqual(UpdateInstaller.sanitized("../../ArcX.dmg"), "ArcX.dmg")
        XCTAssertEqual(UpdateInstaller.sanitized(".hidden.dmg"), "ArcX-update.dmg")
    }

    // MARK: Download flow

    func testDownloadVerifiesThenOpensTheDiskImage() async throws {
        let downloads = try makeTemporaryDirectory()
        let network = FakeNetwork()
        let checksumURL = URL(string: "\(Self.base)/download/v1.0.2/ArcX-1.0.2.dmg.sha256")!
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON()
        network.responses[checksumURL] = Data("\(try sha256(network.imageBytes))  ArcX-1.0.2.dmg\n".utf8)
        let opened = OpenedFiles()
        let controller = makeController(network: network, downloads: downloads, opened: opened)

        _ = await controller.check(.manual)
        controller.download()
        try await waitForDownload(controller)

        let placed = downloads.appendingPathComponent("ArcX-1.0.2.dmg")
        XCTAssertEqual(controller.phase, .opened(placed))
        XCTAssertEqual(opened.urls, [placed])
        XCTAssertEqual(try Data(contentsOf: placed), network.imageBytes)
        XCTAssertEqual(network.downloads, 1)
        XCTAssertEqual(contents(of: downloads), ["ArcX-1.0.2.dmg"])
    }

    func testDownloadWithWrongChecksumIsDeletedAndNotOpened() async throws {
        let downloads = try makeTemporaryDirectory()
        let network = FakeNetwork()
        let checksumURL = URL(string: "\(Self.base)/download/v1.0.2/ArcX-1.0.2.dmg.sha256")!
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON()
        network.responses[checksumURL] = Data("\(String(repeating: "1", count: 64))  ArcX-1.0.2.dmg\n".utf8)
        let opened = OpenedFiles()
        let controller = makeController(network: network, downloads: downloads, opened: opened)

        _ = await controller.check(.manual)
        controller.download()
        try await waitForDownload(controller)

        XCTAssertEqual(controller.phase, .failed(UpdateError.message(for: UpdateError.checksumMismatch)))
        XCTAssertEqual(opened.urls, [])
        XCTAssertEqual(contents(of: downloads), [])

        // Retry starts over; Later clears the error.
        controller.later()
        XCTAssertEqual(controller.phase, .idle)
        XCTAssertFalse(controller.cardRequested)
    }

    func testMalformedChecksumFileStopsBeforeDownloading() async throws {
        let downloads = try makeTemporaryDirectory()
        let network = FakeNetwork()
        let checksumURL = URL(string: "\(Self.base)/download/v1.0.2/ArcX-1.0.2.dmg.sha256")!
        network.responses[UpdateRequests.latestReleaseURL] = releaseJSON()
        network.responses[checksumURL] = Data("<html>Not Found</html>".utf8)
        let opened = OpenedFiles()
        let controller = makeController(network: network, downloads: downloads, opened: opened)

        _ = await controller.check(.manual)
        controller.download()
        try await waitForDownload(controller)

        XCTAssertEqual(controller.phase, .failed(UpdateError.message(for: UpdateError.malformedChecksum)))
        XCTAssertEqual(network.downloads, 0, "the disk image is never fetched")
        XCTAssertEqual(opened.urls, [])
        XCTAssertEqual(contents(of: downloads), [])
    }
}
