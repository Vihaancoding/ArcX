import Foundation
import EventKit

/// Morning Briefing and developer preferences. Everything is opt-in except the briefing being available.
@MainActor
final class BriefingSettings: ObservableObject {
    nonisolated static let enabledKey = "briefingEnabled"
    nonisolated static let autoShowKey = "briefingAutoShow"
    nonisolated static let lastShownKey = "briefingLastShownDay"
    nonisolated static let feedKey = "briefingShowFeed"
    nonisolated static let calendarKey = "briefingCalendar"
    nonisolated static let remindersKey = "briefingReminders"
    nonisolated static let developerKey = "developerMode"
    nonisolated static let aiTidyKey = "aiTidy"

    /// False removes the briefing everywhere: start page, command bar, menus and the daily launch.
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: Self.enabledKey) } }
    /// Show the briefing the first time ArcX opens each day.
    @Published var autoShow: Bool { didSet { defaults.set(autoShow, forKey: Self.autoShowKey) } }
    @Published var showFeed: Bool { didSet { defaults.set(showFeed, forKey: Self.feedKey) } }
    @Published var calendarOn: Bool { didSet { defaults.set(calendarOn, forKey: Self.calendarKey) } }
    @Published var remindersOn: Bool { didSet { defaults.set(remindersOn, forKey: Self.remindersKey) } }
    /// Developer menus and the Web Inspector. Off hides them and stops web views from being inspectable.
    @Published var developerMode: Bool { didSet { defaults.set(developerMode, forKey: Self.developerKey) } }
    /// Tidy also groups tabs by topic using the model set up for the site gate (off by default).
    @Published var aiTidy: Bool { didSet { defaults.set(aiTidy, forKey: Self.aiTidyKey) } }

    private let defaults: UserDefaults
    private let calendar: Calendar

    init(defaults: UserDefaults, calendar: Calendar = .current) {
        self.defaults = defaults
        self.calendar = calendar
        enabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        autoShow = defaults.object(forKey: Self.autoShowKey) as? Bool ?? false
        showFeed = defaults.object(forKey: Self.feedKey) as? Bool ?? true
        calendarOn = defaults.object(forKey: Self.calendarKey) as? Bool ?? false
        remindersOn = defaults.object(forKey: Self.remindersKey) as? Bool ?? false
        developerMode = defaults.object(forKey: Self.developerKey) as? Bool ?? true
        aiTidy = defaults.object(forKey: Self.aiTidyKey) as? Bool ?? false
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// True once per calendar day, on the first launch: it also marks the day as shown.
    func takeDailyShow(now: Date = Date()) -> Bool {
        guard enabled, autoShow else { return false }
        let key = dayKey(now)
        guard defaults.string(forKey: Self.lastShownKey) != key else { return false }
        defaults.set(key, forKey: Self.lastShownKey)
        return true
    }
}

/// Today's events and due reminders, read from the calendar on this Mac. Nothing is read until the
/// user turns a source on in Settings (or the briefing) and macOS grants access; each source is
/// separate, and "no access" is never shown as "nothing today".
@MainActor
final class DayAgenda: ObservableObject {
    enum Source: String, CaseIterable, Identifiable {
        case calendar = "Calendar"
        case reminders = "Reminders"
        var id: String { rawValue }
        var symbol: String { self == .calendar ? "calendar" : "checklist" }
    }

    enum Phase: Equatable {
        case off
        case needsAccess
        case denied
        case loading
        case ready(count: Int)
        case failed(String)
    }

    struct Entry: Identifiable, Equatable, Sendable {
        let id: String
        let title: String
        let start: Date?
        let end: Date?
        let allDay: Bool
        let list: String
    }

    @Published private(set) var phases: [Source: Phase] = [.calendar: .off, .reminders: .off]
    @Published private(set) var entries: [Source: [Entry]] = [:]
    @Published private(set) var loadedAt: Date?

    private lazy var store = EKEventStore()

    /// What a source shows given the switch and the system's authorization. Pure, so it is tested.
    nonisolated static func phase(enabled: Bool, status: EKAuthorizationStatus) -> Phase {
        guard enabled else { return .off }
        switch status {
        case .fullAccess: return .loading
        case .notDetermined: return .needsAccess
        default: return .denied
        }
    }

    func status(for source: Source) -> EKAuthorizationStatus {
        EKEventStore.authorizationStatus(for: source == .calendar ? .event : .reminder)
    }

    /// Reads whatever is already allowed. Never shows a permission prompt.
    func refresh(settings: BriefingSettings, now: Date = Date()) async {
        for source in Source.allCases {
            let enabled = source == .calendar ? settings.calendarOn : settings.remindersOn
            let phase = Self.phase(enabled: enabled, status: status(for: source))
            phases[source] = phase
            guard phase == .loading else {
                entries[source] = nil
                continue
            }
            let list = await load(source, now: now)
            entries[source] = list
            phases[source] = .ready(count: list.count)
        }
        loadedAt = now
    }

    /// Asks macOS for access. Called only from the switch the user flips.
    func requestAccess(for source: Source) async -> Bool {
        do {
            if source == .calendar { return try await store.requestFullAccessToEvents() }
            return try await store.requestFullAccessToReminders()
        } catch {
            phases[source] = .failed(error.localizedDescription)
            return false
        }
    }

    private func load(_ source: Source, now: Date) async -> [Entry] {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        switch source {
        case .calendar:
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            return store.events(matching: predicate)
                .sorted { $0.startDate < $1.startDate }
                .prefix(12)
                .map { Entry(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? "Untitled",
                             start: $0.startDate, end: $0.endDate, allDay: $0.isAllDay, list: $0.calendar?.title ?? "") }
        case .reminders:
            let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: end, calendars: nil)
            return await withCheckedContinuation { continuation in
                store.fetchReminders(matching: predicate) { reminders in
                    let mapped = (reminders ?? []).prefix(12).map {
                        Entry(id: $0.calendarItemIdentifier, title: $0.title ?? "Untitled",
                              start: $0.dueDateComponents?.date, end: nil, allDay: false, list: $0.calendar?.title ?? "")
                    }
                    continuation.resume(returning: mapped)
                }
            }
        }
    }
}
