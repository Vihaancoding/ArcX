import AppKit
import UserNotifications

/// Browsing time per day and site, kept on this Mac (a JSON file next to the other ArcX data).
/// Nothing is sent anywhere, and only what the feature shows is stored: seconds per host per day.
struct ScreenTimeData: Codable, Equatable {
    /// "yyyy-MM-dd" in the local calendar → seconds per site (host without "www.").
    var days: [String: [String: Double]] = [:]
}

@MainActor
final class ScreenTimeStore: ObservableObject {
    nonisolated static let enabledKey = "screenTimeEnabled"
    nonisolated static let goalMinutesKey = "screenTimeGoalMinutes"
    nonisolated static let remindersKey = "screenTimeReminders"
    nonisolated static let notifiedDayKey = "screenTimeNotifiedDay"
    nonisolated static let file = "screentime.json"
    nonisolated static let retentionDays = 90

    @Published private(set) var data: ScreenTimeData
    private let persists: Bool
    private let calendar: Calendar
    private var saveWorkItem: DispatchWorkItem?

    init(persists: Bool = true, calendar: Calendar = .current) {
        self.persists = persists
        self.calendar = calendar
        data = persists ? (Persistence.load(ScreenTimeData.self, from: Self.file) ?? ScreenTimeData()) : ScreenTimeData()
    }

    // MARK: Recording

    /// Adds browsing time for `host` to the day containing `date`.
    func add(seconds: TimeInterval, host: String, on date: Date) {
        guard seconds > 0, !host.isEmpty else { return }
        data.days[dayKey(date), default: [:]][host, default: 0] += seconds
        pruneOldDays(relativeTo: date)
        scheduleSave()
    }

    /// Adds the interval `start`..<`end` for `host`, split at local midnight so each part is
    /// booked to the day it happened on.
    func add(from start: Date, to end: Date, host: String) {
        for part in Self.splitAtMidnight(from: start, to: end, calendar: calendar) {
            add(seconds: part.seconds, host: host, on: part.start)
        }
    }

    /// `start`..<`end` cut at each local midnight (in `calendar`'s time zone): one part per day,
    /// in order. Empty when `end` is not after `start`.
    nonisolated static func splitAtMidnight(from start: Date, to end: Date,
                                            calendar: Calendar) -> [(start: Date, seconds: TimeInterval)] {
        guard end > start else { return [] }
        var parts: [(start: Date, seconds: TimeInterval)] = []
        var cursor = start
        while cursor < end {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: cursor)) ?? end
            let partEnd = min(end, nextDay > cursor ? nextDay : end)
            parts.append((start: cursor, seconds: partEnd.timeIntervalSince(cursor)))
            cursor = partEnd
        }
        return parts
    }

    // MARK: Reading

    func total(on date: Date) -> TimeInterval {
        data.days[dayKey(date)]?.values.reduce(0, +) ?? 0
    }

    /// Seconds on `domain` and its subdomains that day.
    func seconds(on date: Date, matching domain: String) -> TimeInterval {
        (data.days[dayKey(date)] ?? [:]).reduce(0) { $0 + (SiteRules.matches(host: $1.key, domain: domain) ? $1.value : 0) }
    }

    /// Sites for the day, longest first.
    func sites(on date: Date, limit: Int = 8) -> [(host: String, seconds: TimeInterval)] {
        (data.days[dayKey(date)] ?? [:])
            .map { (host: $0.key, seconds: $0.value) }
            .sorted { $0.seconds != $1.seconds ? $0.seconds > $1.seconds : $0.host < $1.host }
            .prefix(limit)
            .map { $0 }
    }

    /// Totals for the last `count` days ending at `date`, oldest first.
    func totals(days count: Int, endingAt date: Date) -> [(day: Date, seconds: TimeInterval)] {
        (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: date).map { ($0, total(on: $0)) }
        }
    }

    func clear() {
        data = ScreenTimeData()
        saveNow()
    }

    // MARK: Persistence

    func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func pruneOldDays(relativeTo date: Date) {
        guard data.days.count > Self.retentionDays,
              let cutoff = calendar.date(byAdding: .day, value: -Self.retentionDays, to: date) else { return }
        let oldest = dayKey(cutoff)
        data.days = data.days.filter { $0.key >= oldest }
    }

    private func scheduleSave() {
        guard persists, saveWorkItem == nil else { return }
        // At most one write every 30 s, however often time is added.
        let item = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.saveNow() }
        }
        saveWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: item)
    }

    func saveNow(synchronously: Bool = false) {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        guard persists else { return }
        Persistence.save(data, to: Self.file, synchronously: synchronously)
    }

    // MARK: Formatting

    nonisolated static func format(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if seconds < 30 { return seconds < 1 ? "0 min" : "< 1 min" }
        if minutes < 60 { return "\(max(minutes, 1)) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

/// Measures browsing time from what ArcX already knows, without polling the pages.
///
/// What counts: time while ArcX is the active app, a window is visible, the Mac is awake, you used
/// the keyboard or pointer in the last five minutes, and the page you are looking at (the selected
/// tab, or the Peek over it) is a web page. Each moment belongs to one site, so tabs, split view
/// and Peek never double count. Background tabs are not counted, even while they play audio.
/// Time is credited when something changes (tab, page, app focus, sleep) and every 30 seconds
/// while counting; the timer exists only while a site is being counted.
@MainActor
final class ScreenTimeTracker {
    /// What the tracker needs to know about the moment, gathered by the owner.
    struct Context: Equatable {
        var appIsActive = false
        var windowIsVisible = false
        var macIsAwake = true
        /// Seconds since the last keyboard or pointer event.
        var idleSeconds: TimeInterval = 0
        var page: URL?
    }

    /// After this long without input, time stops counting.
    nonisolated static let idleLimit: TimeInterval = 300
    /// The most one credit can add. While counting, the timer credits every 30 s (give or take
    /// its 10 s tolerance), so a longer gap means the timer could not run, for example while the
    /// Mac slept without telling us: that time is not browsing.
    nonisolated static let maxCreditGap: TimeInterval = 60

    private let store: ScreenTimeStore
    private let isEnabled: () -> Bool
    private let context: () -> Context
    /// Called once per day, the first time the day's total reaches the goal.
    var onGoalReached: ((TimeInterval) -> Void)?

    private var site: String?
    private var since: Date?
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    /// Set between the Mac (or its displays) going to sleep and waking up.
    private var macAsleep = false

    init(store: ScreenTimeStore,
         isEnabled: @escaping () -> Bool = { UserDefaults.standard.object(forKey: ScreenTimeStore.enabledKey) as? Bool ?? true },
         context: @escaping () -> Context) {
        self.store = store
        self.isEnabled = isEnabled
        self.context = context
    }

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSApplication.didHideNotification, NSApplication.didUnhideNotification,
                     NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        // Sleep credits the time up to now and stops counting; waking starts again from then.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setMacAsleep(true) }
            })
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification] {
            workspaceObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setMacAsleep(false) }
            })
        }
        refresh()
    }

    func stop() {
        let now = Date()
        apply(Context(), now: now)
        timer?.invalidate()
        timer = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers = []
    }

    /// Re-reads the context. Cheap: call it whenever the page, tab or focus may have changed.
    func refresh(now: Date = Date()) {
        var current = isEnabled() ? context() : Context()
        if macAsleep { current.macIsAwake = false }
        apply(current, now: now)
    }

    func setMacAsleep(_ asleep: Bool, now: Date = Date()) {
        macAsleep = asleep
        refresh(now: now)
    }

    /// Credits the time so far and writes it out (quit, or when counting is turned off).
    func flush(now: Date = Date()) {
        credit(until: now)
        store.saveNow(synchronously: true)
    }

    /// The core: given the moment, credit the site that was being counted and switch to the one
    /// that should be. Separate from `refresh` so it can be tested with made-up times.
    func apply(_ context: Context, now: Date) {
        let wanted = isEnabled() ? Self.countedSite(for: context) : nil
        if wanted == site {
            // Same site (or still nothing): top up on the timer's ticks, nothing to switch.
            if site != nil { credit(until: now) }
            return
        }
        credit(until: now)
        site = wanted
        since = wanted == nil ? nil : now
        updateTimer()
    }

    /// The site the moment belongs to, or nil when it should not count.
    nonisolated static func countedSite(for context: Context) -> String? {
        guard context.appIsActive, context.windowIsVisible, context.macIsAwake,
              context.idleSeconds < idleLimit,
              let page = context.page, let scheme = page.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else { return nil }
        return page.siteHost
    }

    private func credit(until now: Date) {
        guard let site, let start = since else { return }
        let seconds = Self.creditedSeconds(from: start, to: now)
        since = now
        guard seconds > 0 else { return }
        // Split at midnight so time after midnight lands on the new day, as the goal and
        // limits (which read "today") expect.
        store.add(from: start, to: start.addingTimeInterval(seconds), host: site)
        checkGoal(now: now)
    }

    /// How much of `start`..<`now` is credited: all of it, up to `maxCreditGap`.
    nonisolated static func creditedSeconds(from start: Date, to now: Date) -> TimeInterval {
        min(max(0, now.timeIntervalSince(start)), maxCreditGap)
    }

    private func checkGoal(now: Date) {
        let minutes = UserDefaults.standard.integer(forKey: ScreenTimeStore.goalMinutesKey)
        guard minutes > 0, UserDefaults.standard.bool(forKey: ScreenTimeStore.remindersKey) else { return }
        let key = store.dayKey(now)
        guard UserDefaults.standard.string(forKey: ScreenTimeStore.notifiedDayKey) != key else { return }
        let total = store.total(on: now)
        guard total >= TimeInterval(minutes) * 60 else { return }
        UserDefaults.standard.set(key, forKey: ScreenTimeStore.notifiedDayKey)
        onGoalReached?(total)
    }

    private func updateTimer() {
        if site != nil, timer == nil {
            let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            timer.tolerance = 10
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else if site == nil {
            timer?.invalidate()
            timer = nil
        }
    }
}

/// The goal reminder: one local notification a day, only if you turned reminders on.
enum ScreenTimeReminder {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    static func post(total: TimeInterval) {
        let content = UNMutableNotificationContent()
        content.title = "Daily browsing goal reached"
        content.body = "You've spent \(ScreenTimeStore.format(total)) in ArcX today."
        let request = UNNotificationRequest(identifier: "arcx.screentime.goal", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
