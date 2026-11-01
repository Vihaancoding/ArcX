import XCTest
@testable import ArcX

@MainActor
final class FocusAndLimitsTests: XCTestCase {
    private func defaults() -> UserDefaults {
        let suite = "arcx.tests.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        d.removePersistentDomain(forName: suite)
        return d
    }

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func testNormalizeAndMatch() {
        XCTAssertEqual(SiteRules.normalize("https://www.Reddit.com/r/swift?x=1"), "reddit.com")
        XCTAssertEqual(SiteRules.normalize(" news.ycombinator.com "), "news.ycombinator.com")
        XCTAssertNil(SiteRules.normalize("not a site"))
        XCTAssertNil(SiteRules.normalize("localhost"))
        XCTAssertTrue(SiteRules.matches(host: "old.reddit.com", domain: "reddit.com"))
        XCTAssertFalse(SiteRules.matches(host: "notreddit.com", domain: "reddit.com"))
    }

    func testFocusBlocksListedSitesOnlyWhileActive() {
        let focus = FocusMode(defaults: defaults())
        focus.addDomain("reddit.com")
        XCTAssertFalse(focus.isBlocked(host: "reddit.com", at: t0), "off by default")
        focus.start(minutes: 25, now: t0)
        XCTAssertTrue(focus.isBlocked(host: "www.reddit.com".replacingOccurrences(of: "www.", with: ""), at: t0))
        XCTAssertTrue(focus.isBlocked(host: "old.reddit.com", at: t0.addingTimeInterval(60)))
        XCTAssertFalse(focus.isBlocked(host: "example.com", at: t0))
        focus.end()
        XCTAssertFalse(focus.isBlocked(host: "reddit.com", at: t0))
    }

    func testTimedFocusExpiresByItselfAndRemainingIsAccurate() {
        let focus = FocusMode(defaults: defaults())
        focus.start(minutes: 10, now: t0)
        XCTAssertEqual(focus.remaining(at: t0.addingTimeInterval(120)) ?? 0, 480, accuracy: 0.5)
        XCTAssertFalse(focus.isActive(at: t0.addingTimeInterval(601)))
        XCTAssertTrue(focus.isOn, "reading doesn't mutate")
        XCTAssertTrue(focus.expireIfNeeded(now: t0.addingTimeInterval(601)))
        XCTAssertFalse(focus.isOn)
    }

    func testFocusAndDomainsSurviveRestart() {
        let d = defaults()
        let first = FocusMode(defaults: d)
        first.addDomain("reddit.com")
        first.start(minutes: nil, now: t0)
        let second = FocusMode(defaults: d)
        XCTAssertTrue(second.isActive())
        XCTAssertEqual(second.blockedDomains, ["reddit.com"])
    }

    func testAFocusSessionThatEndedWhileQuitIsOffOnRelaunch() {
        let d = defaults()
        let first = FocusMode(defaults: d)
        first.start(minutes: 1, now: Date(timeIntervalSinceNow: -3600))
        XCTAssertFalse(FocusMode(defaults: d).isOn)
    }

    func testAllowForTenMinutesIsTemporary() {
        let focus = FocusMode(defaults: defaults())
        focus.addDomain("reddit.com")
        focus.start(minutes: nil, now: t0)
        focus.allow(host: "reddit.com", minutes: 10, now: t0)
        XCTAssertFalse(focus.isBlocked(host: "reddit.com", at: t0.addingTimeInterval(300)))
        XCTAssertTrue(focus.isBlocked(host: "reddit.com", at: t0.addingTimeInterval(601)))
    }

    func testDailyLimitVerdicts() {
        let limits = UsageLimits(defaults: defaults())
        let store = ScreenTimeStore(persists: false)
        limits.dailyMinutes = 60
        XCTAssertEqual(limits.verdict(host: "a.com", store: store, now: t0), .ok)
        store.add(seconds: 52 * 60, host: "a.com", on: t0)
        if case .approaching(let remaining, let scope) = limits.verdict(host: "a.com", store: store, now: t0) {
            XCTAssertEqual(remaining, 8 * 60, accuracy: 1)
            XCTAssertEqual(scope, .daily)
        } else { XCTFail("expected a warning with 8 minutes left") }
        store.add(seconds: 9 * 60, host: "a.com", on: t0)
        XCTAssertEqual(limits.verdict(host: "b.com", store: store, now: t0), .reached(.daily))
    }

    func testSiteLimitCoversSubdomainsAndLeavesOtherSitesAlone() {
        let limits = UsageLimits(defaults: defaults())
        let store = ScreenTimeStore(persists: false)
        limits.setSiteLimit("reddit.com", minutes: 15)
        store.add(seconds: 16 * 60, host: "old.reddit.com", on: t0)
        XCTAssertEqual(limits.verdict(host: "reddit.com", store: store, now: t0), .reached(.site("reddit.com")))
        XCTAssertEqual(limits.verdict(host: "example.com", store: store, now: t0), .ok)
    }

    func testSuspendingAndDisablingLimits() {
        let limits = UsageLimits(defaults: defaults())
        let store = ScreenTimeStore(persists: false)
        limits.dailyMinutes = 15
        store.add(seconds: 20 * 60, host: "a.com", on: t0)
        XCTAssertEqual(limits.verdict(host: "a.com", store: store, now: t0), .reached(.daily))
        limits.suspend(minutes: 15, now: t0)
        XCTAssertEqual(limits.verdict(host: "a.com", store: store, now: t0.addingTimeInterval(600)), .ok)
        XCTAssertEqual(limits.verdict(host: "a.com", store: store, now: t0.addingTimeInterval(901)), .reached(.daily))
        limits.enabled = false
        XCTAssertEqual(limits.verdict(host: "a.com", store: store, now: t0.addingTimeInterval(901)), .ok)
    }

    func testLimitsStartOverAtTheNextDay() {
        let limits = UsageLimits(defaults: defaults())
        let store = ScreenTimeStore(persists: false)
        limits.dailyMinutes = 15
        store.add(seconds: 20 * 60, host: "a.com", on: t0)
        XCTAssertEqual(limits.verdict(host: "a.com", store: store, now: t0.addingTimeInterval(86_400 + 3600)), .ok)
    }

    func testPageBlockCombinesFocusAndLimitsWithoutContradiction() throws {
        let session = SessionRecord(version: SessionRecord.currentVersion, spaces: [], favorites: [],
                                    sidebarVisible: true).normalized()
        let state = BrowserState(session: session)
        let tab = try XCTUnwrap(state.newTab(url: URL(string: "https://www.reddit.com/r/swift"), select: false))
        XCTAssertNil(state.pageBlock(for: tab) as PageBlock?, "nothing applies by default")
        state.focus.addDomain("reddit.com")
        state.startFocus(minutes: nil)
        XCTAssertEqual(state.pageBlock(for: tab), .focus(host: "reddit.com"))
        state.endFocus()
        XCTAssertNil(state.pageBlock(for: tab))
    }
}
