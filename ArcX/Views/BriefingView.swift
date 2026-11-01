import SwiftUI
import AppKit

/// The Morning Briefing: a full-pane HUD over the content area. Everything on it is read from this
/// Mac's own data (tabs, Archive, Screen Time, Focus, saved items) or from sources the user added.
struct BriefingView: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var feeds: FeedService
    @ObservedObject var agenda: DayAgenda
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var screenTime: ScreenTimeStore

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width >= 900
            ZStack {
                HUD.background
                HUDGrid()
                VStack(spacing: 0) {
                    BriefingStatusStrip(focus: focus, limits: limits, screenTime: screenTime)
                    Rectangle().fill(HUD.line).frame(height: 0.5)
                    ScrollView {
                        Group {
                            if wide {
                                HStack(alignment: .top, spacing: 16) {
                                    VStack(spacing: 16) { primaryColumn }.frame(maxWidth: .infinity)
                                    VStack(spacing: 16) { secondaryColumn }.frame(width: min(400, proxy.size.width * 0.36))
                                }
                            } else {
                                VStack(spacing: 16) { primaryColumn; secondaryColumn }
                            }
                        }
                        .frame(maxWidth: 1240)
                        .padding(20)
                        .frame(maxWidth: .infinity)
                    }
                }
                // Esc closes it, wherever the keyboard focus is.
                Button("Close Briefing") { state.hideBriefing() }
                    .keyboardShortcut(.escape, modifiers: [])
                    .frame(width: 0, height: 0)
                    .opacity(0)
                    .accessibilityHidden(true)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Morning Briefing")
        .accessibilityIdentifier("briefing")
    }

    @ViewBuilder private var primaryColumn: some View {
        BriefingMainPanel(workspace: workspace, agenda: agenda, focus: focus, limits: limits, screenTime: screenTime)
        ContinuePanel(workspace: workspace)
        if state.briefing.showFeed {
            FeedPanel(workspace: workspace, feeds: feeds)
        }
    }

    @ViewBuilder private var secondaryColumn: some View {
        FocusPanel(workspace: workspace, focus: focus, limits: limits, screenTime: screenTime)
        ReadingQueuePanel(workspace: workspace)
        DayPanel(agenda: agenda)
        NotesPanel(workspace: workspace)
    }
}

// MARK: - Status strip

private struct BriefingStatusStrip: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var screenTime: ScreenTimeStore

    var body: some View {
        HStack(spacing: 18) {
            HStack(spacing: 8) {
                StatusDot(color: HUD.cyan)
                Text("ARCX").font(HUD.micro(11)).tracking(2).foregroundStyle(HUD.text)
                Text("MORNING BRIEFING").font(HUD.micro(10)).tracking(1.4).foregroundStyle(HUD.textFaint)
            }
            Spacer(minLength: 8)
            ViewThatFits(in: .horizontal) {
                items(compact: false)
                items(compact: true)
            }
            Button {
                state.hideBriefing()
            } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(HUD.textDim)
            .help("Close  Esc")
            .accessibilityLabel("Close Morning Briefing")
        }
        .padding(.horizontal, 20)
        .frame(height: 44)
    }

    private func items(compact: Bool) -> some View {
        HStack(spacing: 18) {
            if !compact {
                Text(Date(), format: .dateTime.weekday(.wide).day().month(.abbreviated))
                    .font(HUD.micro(11)).foregroundStyle(HUD.textDim)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date, format: .dateTime.hour().minute().second())
                    .font(HUD.micro(12)).monospacedDigit().foregroundStyle(HUD.text)
            }
            if !compact, let space = state.currentSpace {
                HStack(spacing: 6) {
                    Circle().fill(space.color).frame(width: 7, height: 7)
                    Text(space.name.uppercased()).font(HUD.micro(10.5)).tracking(0.8).foregroundStyle(HUD.textDim)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Space \(space.name)")
            }
            focusIndicator
            if !compact { usageIndicator }
            if !compact { browserIndicator }
        }
    }

    private var focusIndicator: some View {
        HStack(spacing: 6) {
            StatusDot(color: focus.isActive() ? HUD.cyan : HUD.textFaint, pulsing: focus.isActive())
            if focus.isActive() {
                if focus.endsAt != nil {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("FOCUS " + HUDFormat.duration(focus.remaining(at: context.date) ?? 0))
                            .font(HUD.micro(10.5)).monospacedDigit().foregroundStyle(HUD.cyan)
                    }
                } else {
                    Text("FOCUS ON").font(HUD.micro(10.5)).foregroundStyle(HUD.cyan)
                }
            } else {
                Text("FOCUS OFF").font(HUD.micro(10.5)).foregroundStyle(HUD.textFaint)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("briefing-focus-status")
    }

    @ViewBuilder private var usageIndicator: some View {
        let tracking = UserDefaults.standard.object(forKey: ScreenTimeStore.enabledKey) as? Bool ?? true
        if tracking {
            let used = screenTime.total(on: Date())
            HStack(spacing: 6) {
                Text("TODAY " + ScreenTimeStore.format(used)).font(HUD.micro(10.5)).foregroundStyle(HUD.textDim)
                if limits.enabled, limits.dailyMinutes > 0 {
                    let left = TimeInterval(limits.dailyMinutes) * 60 - used
                    Text(left > 0 ? "· \(ScreenTimeStore.format(left)) LEFT" : "· LIMIT REACHED")
                        .font(HUD.micro(10.5)).foregroundStyle(left > 0 ? HUD.textDim : HUD.amber)
                }
            }
            .accessibilityElement(children: .combine)
        } else {
            Text("TIME TRACKING OFF").font(HUD.micro(10.5)).foregroundStyle(HUD.textFaint)
        }
    }

    private var browserIndicator: some View {
        let tabs = state.allTabs
        let live = tabs.filter { $0.webView != nil }.count
        return Text("\(tabs.count) TABS · \(live) LIVE").font(HUD.micro(10.5)).foregroundStyle(HUD.textFaint)
            .help("Open tabs, and how many currently hold a loaded page")
    }
}

// MARK: - Main panel

private struct BriefingMainPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var agenda: DayAgenda
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var screenTime: ScreenTimeStore
    @State private var newPriority = ""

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
        HUDPanel(code: "01", title: "Briefing") {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(HUDFormat.greeting(hour: Calendar.current.component(.hour, from: Date())) + ".")
                        .font(HUD.display).foregroundStyle(HUD.text)
                    ForEach(summary.lines, id: \.self) { line in
                        Text(line).font(HUD.body).foregroundStyle(HUD.textDim)
                    }
                    Text("SUMMARY · COUNTED ON THIS MAC, NO AI MODEL")
                        .font(HUD.micro(9)).tracking(0.8).foregroundStyle(HUD.textFaint).padding(.top, 2)
                }
                priorities
                attention
                HStack(spacing: 8) {
                    if focus.isActive() {
                        Button("END FOCUS") { state.endFocus() }.buttonStyle(HUDButtonStyle(tint: HUD.amber))
                    } else {
                        Button("BEGIN FOCUS · 25 MIN") { state.startFocus(minutes: 25) }
                            .buttonStyle(HUDButtonStyle(prominent: true))
                            .accessibilityIdentifier("briefing-start-focus")
                        Button("50 MIN") { state.startFocus(minutes: 50) }.buttonStyle(HUDButtonStyle())
                    }
                }
            }
        }
    }

    private var priorities: some View {
        let open = workspace.priorities(profileID: state.currentProfileID)
        return VStack(alignment: .leading, spacing: 8) {
            Text("TODAY'S PRIORITIES").font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textFaint)
            if open.isEmpty {
                HUDNote(symbol: "flag", text: "No priorities yet. Add up to three things that matter today.")
            }
            ForEach(open) { item in
                HStack(spacing: 10) {
                    Button { workspace.setDone(item, true) } label: {
                        Image(systemName: "circle").font(.system(size: 14)).foregroundStyle(HUD.cyan)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mark done: \(item.text)")
                    Text(item.text).font(.system(size: 14)).foregroundStyle(HUD.text).lineLimit(2)
                    Spacer(minLength: 0)
                    Button { workspace.removeCapture(item) } label: {
                        Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(HUD.textFaint)
                    }
                    .buttonStyle(.plain)
                    .help("Remove")
                    .accessibilityLabel("Remove priority")
                }
            }
            if open.count < 3 {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 10)).foregroundStyle(HUD.textFaint)
                    TextField("Add a priority", text: $newPriority)
                        .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(HUD.text)
                        .onSubmit {
                            state.quickCapture(.priority, text: newPriority)
                            newPriority = ""
                        }
                        .accessibilityIdentifier("briefing-priority-field")
                }
                .padding(.horizontal, 10).frame(height: 30)
                .overlay(Rectangle().strokeBorder(HUD.line, lineWidth: 0.5))
            } else {
                Text("THREE OPEN · FINISH ONE TO ADD ANOTHER").font(HUD.micro(9)).foregroundStyle(HUD.textFaint)
            }
        }
    }

    private struct Attention: Identifiable {
        let id: String
        let text: String
        var action: String?
        var run: (() -> Void)?
    }

    private var attentionItems: [Attention] {
        var items: [Attention] = []
        let extras = state.duplicateTabGroups().reduce(0) { $0 + $1.extras.count }
        if extras > 0 {
            items.append(Attention(id: "dupes", text: "\(extras) duplicate tab\(extras == 1 ? "" : "s") open",
                                   action: "REVIEW", run: { state.confirmCloseDuplicates() }))
        }
        switch limits.verdict(host: nil, store: screenTime) {
        case .approaching(let remaining, _):
            items.append(Attention(id: "limit", text: "Close to today's browsing limit: \(ScreenTimeStore.format(remaining)) left"))
        case .reached:
            items.append(Attention(id: "limit", text: "Today's browsing limit is reached"))
        case .ok: break
        }
        for feed in workspace.data.feeds {
            if let error = workspace.cache(for: feed)?.error {
                items.append(Attention(id: "feed-\(feed.id)", text: "\(feed.displayName): \(error)"))
            }
        }
        for source in DayAgenda.Source.allCases {
            if agenda.phases[source] == .denied {
                items.append(Attention(id: "agenda-\(source.rawValue)", text: "\(source.rawValue) access is turned off in System Settings"))
            }
        }
        return items
    }

    private var attention: some View {
        let items = attentionItems
        return VStack(alignment: .leading, spacing: 8) {
            Text("NEEDS ATTENTION").font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textFaint)
            if items.isEmpty {
                HUDNote(symbol: "checkmark.circle", text: "Nothing needs attention.", color: HUD.green)
            }
            ForEach(items) { item in
                HStack(spacing: 10) {
                    Rectangle().fill(HUD.amber).frame(width: 2, height: 16)
                    Text(item.text).font(.system(size: 13)).foregroundStyle(HUD.text).lineLimit(2)
                    Spacer(minLength: 8)
                    if let action = item.action, let run = item.run {
                        Button(action, action: run).buttonStyle(HUDButtonStyle(tint: HUD.amber))
                    }
                }
            }
        }
    }
}

// MARK: - Continue where you left off

private struct ContinuePanel: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var workspace: WorkspaceStore

    var body: some View {
        let profile = state.currentProfileID
        let hits = TabTools.search("", in: state.spaces, profileID: profile, limit: 6)
        let archived = state.archivedTabs.prefix(5)
        let sessions = workspace.sessions(profileID: profile)

        HUDPanel(code: "02", title: "Continue", accent: HUD.violet) {
            Button("SAVE SPACE AS SESSION") { state.sessionNameDraft = state.currentSpace?.name ?? "" }
                .buttonStyle(HUDButtonStyle(tint: HUD.violet))
                .disabled(state.currentSpace == nil)
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                spaces
                section("Recent tabs") {
                    if hits.isEmpty { HUDNote(text: "No tabs are open in this profile.") }
                    ForEach(hits) { hit in
                        BriefingRow(action: {
                            state.hideBriefing()
                            withAnimation(DS.Motion.quick) { state.select(hit.tab) }
                        }, label: "Switch to \(hit.tab.displayTitle)") {
                            TabIconView(tab: hit.tab, size: 16)
                        } title: {
                            Text(hit.tab.displayTitle)
                        } detail: {
                            HUDTag(text: "Open", color: HUD.cyan)
                            Text(hit.space.name).font(HUD.micro(10)).foregroundStyle(HUD.textFaint)
                            Text(HUDFormat.relative(hit.tab.lastActive)).font(HUD.micro(10)).foregroundStyle(HUD.textFaint)
                        }
                    }
                }
                section("Closed — from the Archive") {
                    if archived.isEmpty { HUDNote(text: "Nothing archived yet. Tabs you close are kept here.") }
                    ForEach(archived) { item in
                        BriefingRow(action: {
                            state.hideBriefing()
                            state.restoreArchived(item)
                        }, label: "Reopen \(item.title)") {
                            TabIconView(customIcon: item.customIcon, customIconColor: item.customIconColor,
                                        faviconURL: item.faviconURL, pageURL: item.url, size: 16, fallbackText: item.title)
                        } title: {
                            Text(item.customTitle ?? item.title)
                        } detail: {
                            HUDTag(text: "Archived", color: HUD.violet)
                            Text(item.spaceName).font(HUD.micro(10)).foregroundStyle(HUD.textFaint)
                            Text(HUDFormat.relative(item.archivedAt)).font(HUD.micro(10)).foregroundStyle(HUD.textFaint)
                        }
                    }
                    if !state.archivedTabs.isEmpty {
                        Button("OPEN ARCHIVE") {
                            state.historySection = .archived
                            openWindow(id: "history")
                        }
                        .buttonStyle(HUDButtonStyle(tint: HUD.violet))
                    }
                }
                section("Saved sessions") {
                    if sessions.isEmpty {
                        HUDNote(text: "No saved sessions. Save the tabs of a Space to reopen them together later.")
                    }
                    ForEach(sessions) { session in
                        HStack(spacing: 10) {
                            Image(systemName: "square.stack.3d.up").font(.system(size: 12)).foregroundStyle(HUD.violet)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(session.name).font(.system(size: 13)).foregroundStyle(HUD.text)
                                Text("\(session.entries.count) TABS · \(HUDFormat.relative(session.savedAt).uppercased())")
                                    .font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint)
                            }
                            Spacer(minLength: 8)
                            Button("RESTORE") { state.hideBriefing(); state.restoreSession(session) }
                                .buttonStyle(HUDButtonStyle(tint: HUD.violet))
                                .help("Opens the tabs again. Tabs that are already open are skipped; nothing is closed.")
                            Button { workspace.deleteSession(session) } label: {
                                Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(HUD.textFaint)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Delete session \(session.name)")
                        }
                    }
                }
            }
        }
    }

    private var spaces: some View {
        let ranked = state.spaces.sorted {
            ($0.allTabs.map(\.lastActive).max() ?? .distantPast) > ($1.allTabs.map(\.lastActive).max() ?? .distantPast)
        }.prefix(5)
        return section("Recent Spaces") {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { ForEach(Array(ranked)) { spaceChip($0) } }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(Array(ranked)) { spaceChip($0) } }
                }
            }
        }
    }

    private func spaceChip(_ space: Space) -> some View {
        let current = space.id == state.currentSpace?.id
        return Button {
            state.hideBriefing()
            state.selectSpace(space)
        } label: {
            HStack(spacing: 6) {
                SpaceIconView(icon: space.icon, color: space.color, size: 12)
                Text(space.name).font(.system(size: 12)).foregroundStyle(HUD.text)
                Text("\(space.allTabs.count)").font(HUD.micro(10)).foregroundStyle(HUD.textFaint)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .overlay(Rectangle().strokeBorder(current ? HUD.cyan.opacity(0.6) : HUD.line, lineWidth: 0.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Space \(space.name), \(space.allTabs.count) tabs" + (current ? ", current" : ""))
    }

    private func section<Body: View>(_ title: String, @ViewBuilder _ body: () -> Body) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textFaint)
            body()
        }
    }
}

/// One selectable line of a module: icon, title, small metadata.
struct BriefingRow<Leading: View, Title: View, Detail: View>: View {
    let action: () -> Void
    let label: String
    @ViewBuilder var leading: Leading
    @ViewBuilder var title: Title
    @ViewBuilder var detail: Detail
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            leading.frame(width: 18, height: 18)
            title.font(.system(size: 13)).foregroundStyle(HUD.text).lineLimit(1).truncationMode(.tail)
                .layoutPriority(1)
            Spacer(minLength: 8)
            detail
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
        .background(hovering ? Color.white.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: action)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
    }
}
