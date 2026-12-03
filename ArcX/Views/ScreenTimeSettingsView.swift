import SwiftUI

/// Settings › Screen Time: how long you browse and where, kept on this Mac.
struct ScreenTimeSettingsView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        ScreenTimePane(store: state.screenTime, tracker: state.screenTimeTracker, limits: state.limits)
    }
}

private struct ScreenTimePane: View {
    @ObservedObject var store: ScreenTimeStore
    let tracker: ScreenTimeTracker
    @ObservedObject var limits: UsageLimits
    @State private var siteLimitDomain = ""
    @State private var siteLimitMinutes = 30
    @AppStorage(ScreenTimeStore.enabledKey) private var enabled = true
    @AppStorage(ScreenTimeStore.goalMinutesKey) private var goalMinutes = 0
    @AppStorage(ScreenTimeStore.remindersKey) private var reminders = false
    @State private var confirmClear = false

    private static let dailyLimits: [(String, Int)] = [
        ("No limit", 0), ("15 minutes", 15), ("30 minutes", 30), ("1 hour", 60), ("2 hours", 120),
        ("3 hours", 180), ("4 hours", 240)
    ]

    private let goals: [(String, Int)] = [
        ("No goal", 0), ("30 minutes", 30), ("1 hour", 60), ("2 hours", 120),
        ("3 hours", 180), ("4 hours", 240), ("6 hours", 360)
    ]

    var body: some View {
        let today = Date()
        let total = store.total(on: today)
        Form {
            Section {
                Toggle("Track browsing time", isOn: $enabled)
                Text(enabled
                     ? "Counting now: time on web pages while ArcX is the active app and you are using the Mac."
                     : "Tracking is off. Nothing is being recorded.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Today") {
                LabeledContent("Browsing time", value: ScreenTimeStore.format(total))
                Picker("Daily goal", selection: $goalMinutes) {
                    ForEach(goals, id: \.1) { Text($0.0).tag($0.1) }
                }
                if goalMinutes > 0 {
                    ProgressView(value: min(total / (TimeInterval(goalMinutes) * 60), 1))
                        .tint(total >= TimeInterval(goalMinutes) * 60 ? Color.orange : Color.accentColor)
                    Toggle("Remind me when I reach it", isOn: $reminders)
                        .onChange(of: reminders) { _, on in
                            if on { ScreenTimeReminder.requestPermission() }
                        }
                }
            }

            Section {
                Toggle("Use limits", isOn: $limits.enabled)
                Picker("Daily limit", selection: $limits.dailyMinutes) {
                    ForEach(Self.dailyLimits, id: \.1) { Text($0.0).tag($0.1) }
                }
                .disabled(!limits.enabled)
                if limits.dailyMinutes > 0 {
                    let remaining = TimeInterval(limits.dailyMinutes) * 60 - total
                    LabeledContent("Left today", value: remaining > 0 ? ScreenTimeStore.format(remaining) : "None, limit reached")
                }
                ForEach(limits.siteMinutes.keys.sorted(), id: \.self) { domain in
                    HStack {
                        Text(domain)
                        Spacer()
                        Text(ScreenTimeStore.format(TimeInterval(limits.siteMinutes[domain] ?? 0) * 60) + " a day")
                            .foregroundStyle(.secondary)
                        Button { limits.removeSiteLimit(domain) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove limit for \(domain)")
                    }
                }
                HStack {
                    TextField("Site, such as example.com", text: $siteLimitDomain)
                    Picker("", selection: $siteLimitMinutes) {
                        ForEach(Self.dailyLimits.filter { $0.1 > 0 }, id: \.1) { Text($0.0).tag($0.1) }
                    }
                    .labelsHidden()
                    .frame(width: 110)
                    Button("Add") {
                        limits.setSiteLimit(siteLimitDomain, minutes: siteLimitMinutes)
                        if SiteRules.normalize(siteLimitDomain) != nil { siteLimitDomain = "" }
                        tracker.refresh()
                    }
                    .disabled(SiteRules.normalize(siteLimitDomain) == nil)
                }
                if limits.isSuspended(), let until = limits.suspendedUntil {
                    HStack {
                        Text("Limits are paused until \(until.formatted(date: .omitted, time: .shortened)).")
                        Spacer()
                        Button("Resume") { limits.resume(); tracker.refresh() }
                    }
                    .font(.caption)
                }
            } header: {
                Text("Limits")
            } footer: {
                Text("When a limit is reached, ArcX shows a calm page instead of the site. You can continue for 15 minutes, change the limit, or turn limits off here. Days run from midnight to midnight, in your Mac’s time zone. Limits only cover browsing in ArcX, using the time counted above.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Most visited today") {
                let sites = store.sites(on: today)
                if sites.isEmpty {
                    Text(enabled ? "No browsing time recorded yet today." : "Nothing recorded.")
                        .foregroundStyle(.secondary)
                }
                ForEach(sites, id: \.host) { site in
                    SiteRow(host: site.host, seconds: site.seconds, share: total > 0 ? site.seconds / total : 0)
                }
            }

            Section("Last 7 days") {
                WeekBars(days: store.totals(days: 7, endingAt: today))
            }

            Section {
                Button("Clear Screen Time Data…", role: .destructive) { confirmClear = true }
                    .disabled(store.data.days.isEmpty)
            } footer: {
                Text("Only the time per site and day is stored, in a file on this Mac, and kept for 90 days. It is never sent anywhere. Time in background tabs is not counted, and neither is time after five minutes without keyboard or pointer input, so a long video you only watch is counted for its first five minutes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: limits.dailyMinutes) { tracker.refresh() }
        .onChange(of: limits.enabled) { tracker.refresh() }
        .onChange(of: enabled) {
            // Turning it off stops counting at once, and what was counted so far is saved.
            tracker.refresh()
            if !enabled { store.saveNow() }
        }
        .confirmationDialog("Clear all Screen Time data?", isPresented: $confirmClear) {
            Button("Clear Data", role: .destructive) { store.clear() }
        } message: {
            Text("This removes the recorded browsing time for every day.")
        }
    }
}

private struct SiteRow: View {
    let host: String
    let seconds: TimeInterval
    let share: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(host).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text(ScreenTimeStore.format(seconds)).foregroundStyle(.secondary)
            }
            ProgressView(value: min(max(share, 0), 1))
                .tint(Color.accentColor)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WeekBars: View {
    let days: [(day: Date, seconds: TimeInterval)]

    var body: some View {
        let peak = max(days.map(\.seconds).max() ?? 0, 60)
        HStack(alignment: .bottom, spacing: DS.Spacing.xs) {
            ForEach(days, id: \.day) { entry in
                VStack(spacing: 4) {
                    Capsule()
                        .fill(Calendar.current.isDateInToday(entry.day) ? Color.accentColor : Color.secondary.opacity(0.35))
                        .frame(height: max(4, 64 * entry.seconds / peak))
                    Text(entry.day, format: .dateTime.weekday(.narrow))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .help("\(entry.day.formatted(date: .abbreviated, time: .omitted)): \(ScreenTimeStore.format(entry.seconds))")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(entry.day.formatted(date: .complete, time: .omitted))
                .accessibilityValue(ScreenTimeStore.format(entry.seconds))
            }
        }
        .frame(height: 88, alignment: .bottom)
    }
}
