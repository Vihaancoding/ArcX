import XCTest
@testable import ArcX

/// Screen Time across sleep and midnight, the most specific site limit, and summaries that say
/// where they ran, time out clearly, can be cancelled and follow the tab.
@MainActor
final class ScreenTimeAndSummaryFixTests: XCTestCase {
    private var suiteNames: [String] = []

    override func tearDown() {
        for name in suiteNames { UserDefaults().removePersistentDomain(forName: name) }
        suiteNames = []
        super.tearDown()
    }

    private func calendar(_ zone: String = "Europe/London") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func date(_ calendar: Calendar, _ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }

    private func active(_ url: String) -> ScreenTimeTracker.Context {
        ScreenTimeTracker.Context(appIsActive: true, windowIsVisible: true, macIsAwake: true,
                                  idleSeconds: 0, page: URL(string: url)!)
    }

    // MARK: F4 midnight split

    func testIntervalIsSplitAtLocalMidnight() {
        let cal = calendar()
        let start = date(cal, 2026, 3, 10, 23, 59)
        let parts = ScreenTimeStore.splitAtMidnight(from: start, to: start.addingTimeInterval(90), calendar: cal)
        XCTAssertEqual(parts.map(\.seconds), [60, 30])
        XCTAssertEqual(parts[1].start, date(cal, 2026, 3, 11, 0))
    }

    func testIntervalWithinADayIsOnePartAndEmptyIntervalsAreNothing() {
        let cal = calendar("America/New_York")
        let start = date(cal, 2026, 6, 1, 12)
        XCTAssertEqual(ScreenTimeStore.splitAtMidnight(from: start, to: start.addingTimeInterval(45), calendar: cal).map(\.seconds), [45])
        XCTAssertTrue(ScreenTimeStore.splitAtMidnight(from: start, to: start, calendar: cal).isEmpty)
        XCTAssertTrue(ScreenTimeStore.splitAtMidnight(from: start, to: start.addingTimeInterval(-5), calendar: cal).isEmpty)
    }

    func testStoreBooksEachPartToItsOwnDay() {
        let cal = calendar()
        let store = ScreenTimeStore(persists: false, calendar: cal)
        let start = date(cal, 2026, 3, 10, 23, 59)
        store.add(from: start, to: start.addingTimeInterval(90), host: "example.com")
        XCTAssertEqual(store.total(on: date(cal, 2026, 3, 10, 12)), 60)
        XCTAssertEqual(store.total(on: date(cal, 2026, 3, 11, 12)), 30)
    }

    // MARK: F3 sleep and the credit cap

    func testALongGapIsCappedAtOneMinute() {
        XCTAssertEqual(ScreenTimeTracker.creditedSeconds(from: Date(timeIntervalSinceReferenceDate: 0),
                                                         to: Date(timeIntervalSinceReferenceDate: 8 * 3600)),
                       ScreenTimeTracker.maxCreditGap)
        XCTAssertEqual(ScreenTimeTracker.creditedSeconds(from: Date(timeIntervalSinceReferenceDate: 0),
                                                         to: Date(timeIntervalSinceReferenceDate: 30)), 30)
        XCTAssertEqual(ScreenTimeTracker.creditedSeconds(from: Date(timeIntervalSinceReferenceDate: 10),
                                                         to: Date(timeIntervalSinceReferenceDate: 0)), 0)
    }

    func testANightAsleepIsNotCountedAsBrowsing() {
        let cal = calendar()
        let store = ScreenTimeStore(persists: false, calendar: cal)
        let tracker = ScreenTimeTracker(store: store, isEnabled: { true }, context: { ScreenTimeTracker.Context() })
        let evening = date(cal, 2026, 3, 10, 22)
        tracker.apply(active("https://example.com/"), now: evening)
        // No sleep notice arrived; the next thing that happens is the morning.
        tracker.apply(active("https://example.com/"), now: evening.addingTimeInterval(10 * 3600))
        XCTAssertEqual(store.total(on: evening), ScreenTimeTracker.maxCreditGap)
        XCTAssertEqual(store.total(on: evening.addingTimeInterval(10 * 3600)), 0)
    }

    func testSleepStopsCountingAndWakeStartsAgain() {
        let store = ScreenTimeStore(persists: false)
        let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let tracker = ScreenTimeTracker(store: store, isEnabled: { true }, context: {
            ScreenTimeTracker.Context(appIsActive: true, windowIsVisible: true, macIsAwake: true,
                                      idleSeconds: 0, page: URL(string: "https://example.com/")!)
        })
        tracker.refresh(now: t0)
        tracker.setMacAsleep(true, now: t0.addingTimeInterval(20))
        tracker.setMacAsleep(false, now: t0.addingTimeInterval(20 + 3 * 3600))
        tracker.refresh(now: t0.addingTimeInterval(20 + 3 * 3600 + 30))
        let total = store.data.days.values.flatMap { $0.values }.reduce(0, +)
        XCTAssertEqual(total, 50, "20 s before sleep and 30 s after waking, nothing for the night")
    }

    // MARK: F11 most specific site limit

    func testTheMostSpecificSiteLimitWins() {
        let domains = ["reddit.com", "old.reddit.com", "example.com"]
        XCTAssertEqual(UsageLimits.limitDomain(for: "old.reddit.com", in: domains), "old.reddit.com")
        XCTAssertEqual(UsageLimits.limitDomain(for: "x.old.reddit.com", in: domains.reversed()), "old.reddit.com")
        XCTAssertEqual(UsageLimits.limitDomain(for: "www.reddit.com", in: domains), "reddit.com")
        XCTAssertNil(UsageLimits.limitDomain(for: "news.ycombinator.com", in: domains))
    }

    // MARK: F5 where Ollama runs

    func testOnlyLoopbackOllamaAddressesAreLocal() {
        for local in ["http://127.0.0.1:11434", "http://localhost:11434", "http://[::1]:11434", "http://127.0.0.2:8080"] {
            XCTAssertTrue(OllamaProvider.isLoopback(URL(string: local)!), local)
        }
        for remote in ["http://192.168.1.20:11434", "https://ollama.example.com", "http://studio.local:11434",
                       "http://127.0.0.1.example.com:11434"] {
            XCTAssertFalse(OllamaProvider.isLoopback(URL(string: remote)!), remote)
        }
        let remote = OllamaProvider(baseURL: URL(string: "http://192.168.1.20:11434")!, modelSetting: "")
        XCTAssertFalse(remote.isLocal)
        XCTAssertEqual(remote.remoteHost, "192.168.1.20")
        XCTAssertEqual(SummaryModelLabel.text(model: "llama3.2", isLocal: false, remoteHost: "192.168.1.20"),
                       "Llama 3.2 · on 192.168.1.20")
        XCTAssertFalse(SummaryModelLabel.text(model: "llama3.2", isLocal: false, remoteHost: "192.168.1.20")
            .contains("this Mac"))
        let local = OllamaProvider(baseURL: URL(string: OllamaProvider.defaultURL)!, modelSetting: "")
        XCTAssertTrue(local.isLocal)
        XCTAssertNil(local.remoteHost)
    }

    // MARK: F6 timeouts and cancel

    func testATimeoutIsNotReportedAsOllamaNotRunning() async {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [TimingOutProtocol.self]
        let provider = OllamaProvider(baseURL: URL(string: OllamaProvider.defaultURL)!, modelSetting: "llama3.2",
                                      session: URLSession(configuration: config))
        do {
            _ = try await provider.summarize(system: "s", user: "u")
            XCTFail("expected a timeout")
        } catch let error as SummaryError {
            XCTAssertEqual(error, .timedOut)
            XCTAssertEqual(error.title, "The model took too long")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    private func makeSummarizer(_ provider: SummaryProvider) -> PageSummarizer {
        let name = "ArcXTests.summaryfix.\(UUID().uuidString)"
        suiteNames.append(name)
        let summarizer = PageSummarizer(settings: SummarySettings(defaults: UserDefaults(suiteName: name)!),
                                        keyStore: InMemorySummaryKeyStore())
        summarizer.makeProvider = { _, _, _ in provider }
        return summarizer
    }

    private let page = PageText(title: "Birds", url: URL(string: "https://example.com/birds")!,
                                text: "Some article text about birds. It is long enough.")

    func testCancelStopsTheRequestAndIgnoresItsAnswer() async throws {
        let summarizer = makeSummarizer(SlowProvider())
        let token = summarizer.showLoading()
        summarizer.start(page, cacheable: true, token: token)
        XCTAssertEqual(summarizer.phase, .loading)
        summarizer.cancel()
        XCTAssertEqual(summarizer.phase, .idle)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(summarizer.phase, .idle, "a cancelled answer must not show up later")
    }

    func testAPageReadThatFinishesAfterCancelStartsNothing() async throws {
        let summarizer = makeSummarizer(SlowProvider(delay: .milliseconds(10)))
        let token = summarizer.showLoading()
        summarizer.cancel()
        summarizer.start(page, cacheable: true, token: token)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(summarizer.phase, .idle)
    }

    // MARK: F7 the panel follows the tab

    func testChangingTabsResetsTheSummaryPanel() throws {
        let profileID = UUID()
        let space = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: "house.fill",
                                profileID: profileID, pinned: [], tabs: [], favorites: [])
        let state = BrowserState(session: SessionRecord(version: SessionRecord.currentVersion,
                                                        profiles: [ProfileRecord(id: profileID, name: "Default")],
                                                        spaces: [space], selectedSpaceID: space.id,
                                                        favorites: [], sidebarVisible: true))
        let first = try XCTUnwrap(state.newTab(url: URL(string: "https://example.com/one")!, select: true))
        let second = try XCTUnwrap(state.newTab(url: URL(string: "https://example.com/two")!, select: false))
        XCTAssertTrue(state.selectedTab === first)
        state.summaryPanelVisible = true
        state.summarizer.showLoading()
        state.select(second)
        XCTAssertEqual(state.summarizer.phase, .idle)
        XCTAssertNil(state.summarizer.page)
    }
}

/// Answers after a delay; never touches the network.
private final class SlowProvider: SummaryProvider, @unchecked Sendable {
    let delay: Duration
    init(delay: Duration = .milliseconds(200)) { self.delay = delay }
    var id: String { "slow" }
    var modelSetting: String { "slow-model" }
    var isLocal: Bool { true }

    func summarize(system: String, user: String) async throws -> SummaryOutput {
        try? await Task.sleep(for: delay)
        return SummaryOutput(text: "- One.\n- Two.\n- Three.", model: "slow-model")
    }
}

/// Fails every request with a timeout, without any network.
private final class TimingOutProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.timedOut))
    }
    override func stopLoading() {}
}
