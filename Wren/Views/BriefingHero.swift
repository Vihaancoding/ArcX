import SwiftUI

/// The briefing's opening: a large clock and the day's numbers as instrument tiles. Every value is
/// read from this Mac (tabs, queue, priorities, Screen Time, Focus); a tile with nothing to measure
/// says so instead of showing a made-up number.
struct BriefingHero: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var agenda: DayAgenda
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var screenTime: ScreenTimeStore

    private var summary: BriefingSummary {
        let profile = state.currentProfileID
        var value = BriefingSummary()
        let mine = state.spaces.filter { $0.profileID == profile }
        value.openTabs = mine.reduce(0) { $0 + $1.allTabs.count }
        value.spaces = mine.count
        value.openPriorities = workspace.priorities(profileID: profile, limit: 99).count
        value.unreadCount = workspace.readingQueue(profileID: profile).filter { !$0.isCompleted }.count
        value.openTasks = workspace.openTasks(profileID: profile).count
        value.duplicateTabs = state.duplicateTabGroups().reduce(0) { $0 + $1.extras.count }
        value.focusActive = focus.isActive()
        if case .ready = agenda.phases[.calendar] { value.eventsToday = agenda.entries[.calendar]?.count }
        return value
    }

    var body: some View {
        let summary = self.summary
        let profile = state.currentProfileID
        let mineTabs = state.spaces.filter { $0.profileID == profile }.flatMap { $0.allTabs }
        let doneToday = workspace.data.captures.filter {
            $0.profileID == profile && $0.kind == .priority && ($0.doneAt.map { Calendar.current.isDateInToday($0) } ?? false)
        }.count
        let totalPriorities = summary.openPriorities + doneToday

        let tiles = Group {
            Tile(label: "Open tabs", value: "\(summary.openTabs)",
                 detail: "\(mineTabs.filter { $0.webView != nil }.count) loaded · \(summary.spaces) Spaces", accent: HUD.cyan)
            Tile(label: "To read", value: "\(summary.unreadCount)",
                 detail: summary.unreadCount == 1 ? "saved page" : "saved pages", accent: HUD.violet)
            Tile(label: "Priorities", value: totalPriorities == 0 ? "—" : "\(doneToday)/\(totalPriorities)",
                 detail: totalPriorities == 0 ? "none set" : "done today", accent: HUD.green,
                 gauge: totalPriorities == 0 ? nil : Double(doneToday) / Double(totalPriorities))
            usageTile
            focusTile
        }
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                // Wide: the clock on the left, the instruments in two short rows on the right.
                HStack(alignment: .bottom, spacing: 24) {
                    clock
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 150), spacing: 10), count: 3), spacing: 10) { tiles }
                        .frame(minWidth: 500, maxWidth: 640)
                }
                // Narrow: stacked.
                VStack(alignment: .leading, spacing: 16) {
                    clock
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 10)], alignment: .leading, spacing: 10) { tiles }
                }
            }
            Text(summary.lines.joined(separator: "  "))
                .font(.system(size: 13))
                .foregroundStyle(HUD.textDim)
                .fixedSize(horizontal: false, vertical: true)
            Text("COUNTED ON THIS MAC FROM YOUR OWN DATA · NO AI MODEL")
                .font(HUD.micro(9)).tracking(0.8).foregroundStyle(HUD.textFaint)
        }
        .padding(.top, 6)
    }

    private var clock: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Capsule().fill(HUD.accentGradient).frame(width: 22, height: 2)
                Text(HUDFormat.greeting(hour: Calendar.current.component(.hour, from: Date())).uppercased())
                    .font(HUD.micro(11)).tracking(3).foregroundStyle(HUD.cyan)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(context.date, format: .dateTime.hour(.twoDigits(amPM: .omitted)).minute())
                        .font(.system(size: 64, weight: .thin)).monospacedDigit()
                        .foregroundStyle(LinearGradient(colors: [.white, HUD.cyan.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: HUD.cyan.opacity(0.35), radius: 18)
                    Text(context.date, format: .dateTime.second())
                        .font(HUD.micro(20)).monospacedDigit().foregroundStyle(HUD.cyan.opacity(0.85))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(context.date.formatted(date: .omitted, time: .shortened))
            }
            Text(Date(), format: .dateTime.weekday(.wide).month(.wide).day())
                .font(.system(size: 16, weight: .medium)).foregroundStyle(HUD.textDim)
        }
    }

    @ViewBuilder private var usageTile: some View {
        let tracking = UserDefaults.standard.object(forKey: ScreenTimeStore.enabledKey) as? Bool ?? true
        if !tracking {
            Tile(label: "Browsing today", value: "Off", detail: "time tracking is off", accent: HUD.textFaint)
        } else {
            let used = screenTime.total(on: Date())
            if limits.enabled, limits.dailyMinutes > 0 {
                let allowance = TimeInterval(limits.dailyMinutes) * 60
                Tile(label: "Browsing today", value: ScreenTimeStore.format(used),
                     detail: used < allowance ? "\(ScreenTimeStore.format(allowance - used)) left" : "limit reached",
                     accent: used < allowance ? HUD.cyan : HUD.amber, gauge: used / allowance)
            } else {
                Tile(label: "Browsing today", value: ScreenTimeStore.format(used), detail: "no daily limit", accent: HUD.cyan)
            }
        }
    }

    @ViewBuilder private var focusTile: some View {
        if focus.isActive() {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Tile(label: "Focus", value: focus.remaining(at: context.date).map { HUDFormat.duration($0) } ?? "On",
                     detail: focus.endsAt == nil ? "until you end it" : "remaining", accent: HUD.cyan,
                     gauge: focus.progress(at: context.date), pulsing: true)
            }
        } else {
            Tile(label: "Focus", value: "Off", detail: "start one below", accent: HUD.textFaint)
        }
    }
}

/// One instrument: a small label, a large figure, a line of context and, for real fractions, a gauge.
private struct Tile: View {
    let label: String
    let value: String
    let detail: String
    var accent: Color
    var gauge: Double?
    var pulsing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if pulsing { StatusDot(color: accent, pulsing: true) }
                Text(label.uppercased()).font(HUD.micro(9.5)).tracking(1.2).foregroundStyle(HUD.textFaint)
            }
            Text(value)
                .font(.system(size: 30, weight: .light)).monospacedDigit()
                .foregroundStyle(accent == HUD.textFaint ? HUD.textDim : HUD.text)
                .lineLimit(1).minimumScaleFactor(0.7)
            if let gauge { HUDGauge(value: gauge, color: accent) } else { Spacer().frame(height: 3) }
            Text(detail).font(HUD.micro(10)).foregroundStyle(HUD.textDim).lineLimit(1)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 16, tint: accent, strength: 0.9)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value), \(detail)")
    }
}
