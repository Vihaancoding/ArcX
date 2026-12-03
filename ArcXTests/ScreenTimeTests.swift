import XCTest
@testable import ArcX

/// Screen Time counts only what it should, once, and nothing when it is off.
@MainActor
final class ScreenTimeTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }
    private func page(_ string: String) -> URL { URL(string: string)! }

    private func active(_ url: String, idle: TimeInterval = 0) -> ScreenTimeTracker.Context {
        ScreenTimeTracker.Context(appIsActive: true, windowIsVisible: true, macIsAwake: true,
                                  idleSeconds: idle, page: page(url))
    }

    private func makeTracker(enabled: Bool = true) -> (ScreenTimeTracker, ScreenTimeStore) {
        let store = ScreenTimeStore(persists: false)
        let tracker = ScreenTimeTracker(store: store, isEnabled: { enabled }, context: { ScreenTimeTracker.Context() })
        return (tracker, store)
    }

    func testTimeOnAPageIsCreditedToItsSite() {
        let (tracker, store) = makeTracker()
        tracker.apply(active("https://www.example.com/a"), now: at(0))
        tracker.apply(active("https://example.com/b"), now: at(60))      // same site, other page
        tracker.apply(ScreenTimeTracker.Context(), now: at(90))          // ArcX goes to the background

        XCTAssertEqual(store.sites(on: t0).map(\.host), ["example.com"])
        XCTAssertEqual(store.total(on: t0), 90, accuracy: 0.001)
    }

    func testSwitchingSitesCreditsEachOnceWithNoOverlap() {
        let (tracker, store) = makeTracker()
        tracker.apply(active("https://a.example/"), now: at(0))
        tracker.apply(active("https://b.example/"), now: at(40))
        tracker.apply(active("https://a.example/"), now: at(100))
        tracker.apply(ScreenTimeTracker.Context(), now: at(130))

        let sites = Dictionary(uniqueKeysWithValues: store.sites(on: t0).map { ($0.host, $0.seconds) })
        XCTAssertEqual(sites["a.example"] ?? 0, 70, accuracy: 0.001)
        XCTAssertEqual(sites["b.example"] ?? 0, 60, accuracy: 0.001)
        XCTAssertEqual(store.total(on: t0), 130, accuracy: 0.001, "Total equals elapsed time: nothing counted twice")
    }

    func testNothingCountsWhenTheAppIsNotActiveOrTheUserIsIdle() {
        let (tracker, store) = makeTracker()
        var inBackground = active("https://example.com/")
        inBackground.appIsActive = false
        tracker.apply(inBackground, now: at(0))
        tracker.apply(inBackground, now: at(120))
        tracker.apply(active("https://example.com/", idle: ScreenTimeTracker.idleLimit + 1), now: at(240))
        tracker.apply(active("https://example.com/", idle: ScreenTimeTracker.idleLimit + 1), now: at(360))

        XCTAssertEqual(store.total(on: t0), 0)
    }

    func testOnlyWebPagesCount() {
        XCTAssertNil(ScreenTimeTracker.countedSite(for: active("about:blank")))
        XCTAssertNil(ScreenTimeTracker.countedSite(for: active("data:text/html,hi")))
        XCTAssertEqual(ScreenTimeTracker.countedSite(for: active("https://WWW.Example.com/x")), "example.com")
    }

    func testTurningTrackingOffStopsCollectingAtOnce() {
        let (enabledTracker, store) = makeTracker(enabled: true)
        enabledTracker.apply(active("https://example.com/"), now: at(0))
        enabledTracker.apply(ScreenTimeTracker.Context(), now: at(30))
        XCTAssertEqual(store.total(on: t0), 30, accuracy: 0.001)

        let off = ScreenTimeStore(persists: false)
        let disabled = ScreenTimeTracker(store: off, isEnabled: { false }, context: { ScreenTimeTracker.Context() })
        disabled.apply(active("https://example.com/"), now: at(0))
        disabled.apply(active("https://example.com/"), now: at(600))
        XCTAssertEqual(off.total(on: t0), 0, "Disabled: no new usage data is collected")
    }

    func testGoalReminderFiresOncePerDay() {
        let defaults = UserDefaults.standard
        defaults.set(1, forKey: ScreenTimeStore.goalMinutesKey)
        defaults.set(true, forKey: ScreenTimeStore.remindersKey)
        defaults.removeObject(forKey: ScreenTimeStore.notifiedDayKey)
        defer {
            defaults.removeObject(forKey: ScreenTimeStore.goalMinutesKey)
            defaults.removeObject(forKey: ScreenTimeStore.remindersKey)
            defaults.removeObject(forKey: ScreenTimeStore.notifiedDayKey)
        }
        let (tracker, _) = makeTracker()
        var reminders = 0
        tracker.onGoalReached = { _ in reminders += 1 }

        tracker.apply(active("https://example.com/"), now: at(0))
        tracker.apply(active("https://example.com/"), now: at(30))
        XCTAssertEqual(reminders, 0, "Below the goal")
        tracker.apply(active("https://example.com/"), now: at(70))
        tracker.apply(active("https://example.com/"), now: at(130))
        XCTAssertEqual(reminders, 1, "Reached once, reminded once")
    }

    func testStoreRanksSitesAndKeepsDaysApart() {
        let store = ScreenTimeStore(persists: false)
        store.add(seconds: 30, host: "b.example", on: t0)
        store.add(seconds: 90, host: "a.example", on: t0)
        store.add(seconds: 600, host: "a.example", on: t0.addingTimeInterval(86_400 * 2))

        XCTAssertEqual(store.sites(on: t0).map(\.host), ["a.example", "b.example"])
        XCTAssertEqual(store.total(on: t0), 120, accuracy: 0.001)
        XCTAssertEqual(store.total(on: t0.addingTimeInterval(86_400)), 0)
        XCTAssertEqual(store.totals(days: 3, endingAt: t0.addingTimeInterval(86_400 * 2)).map(\.seconds), [120, 0, 600])
        store.clear()
        XCTAssertEqual(store.total(on: t0), 0)
    }

    func testFormatting() {
        XCTAssertEqual(ScreenTimeStore.format(0), "0 min")
        XCTAssertEqual(ScreenTimeStore.format(10), "< 1 min")
        XCTAssertEqual(ScreenTimeStore.format(12 * 60), "12 min")
        XCTAssertEqual(ScreenTimeStore.format(3600), "1 h")
        XCTAssertEqual(ScreenTimeStore.format(3600 + 5 * 60), "1 h 5 min")
    }
}
