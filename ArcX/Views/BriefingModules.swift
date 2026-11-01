import SwiftUI
import AppKit

// MARK: - Focus

struct FocusPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var screenTime: ScreenTimeStore

    var body: some View {
        let profile = state.currentProfileID
        let open = workspace.priorities(profileID: profile, limit: 99).count
        let doneToday = workspace.data.captures.filter {
            $0.profileID == profile && $0.kind == .priority && ($0.doneAt.map { Calendar.current.isDateInToday($0) } ?? false)
        }.count

        HUDPanel(code: "03", title: "Focus") {
            HStack(spacing: 6) {
                StatusDot(color: focus.isActive() ? HUD.cyan : HUD.textFaint, pulsing: focus.isActive())
                Text(focus.isActive() ? "ACTIVE" : "IDLE").font(HUD.micro(9.5)).foregroundStyle(focus.isActive() ? HUD.cyan : HUD.textFaint)
            }
        } content: {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    metric("Priorities", open + doneToday == 0 ? "—" : "\(doneToday) of \(open + doneToday) done")
                    if open + doneToday > 0 { HUDGauge(value: Double(doneToday) / Double(open + doneToday), color: HUD.green) }
                }
                session
                usage
                HStack(spacing: 8) {
                    Button("FOCUS SETTINGS") { NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil) }
                        .buttonStyle(HUDButtonStyle())
                }
            }
        }
    }

    private var session: some View {
        VStack(alignment: .leading, spacing: 6) {
            if focus.isActive() {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 6) {
                        metric("Session", focus.remaining(at: context.date).map { HUDFormat.duration($0) + " left" } ?? "No end time")
                        if let progress = focus.progress(at: context.date) { HUDGauge(value: progress) }
                    }
                }
                Button("END FOCUS") { state.endFocus() }.buttonStyle(HUDButtonStyle(tint: HUD.amber))
            } else {
                metric("Session", "Not running")
                HStack(spacing: 8) {
                    Button("25 MIN") { state.startFocus(minutes: 25) }.buttonStyle(HUDButtonStyle(prominent: true))
                    Button("50 MIN") { state.startFocus(minutes: 50) }.buttonStyle(HUDButtonStyle())
                    Button("OPEN-ENDED") { state.startFocus(minutes: nil) }.buttonStyle(HUDButtonStyle())
                }
            }
        }
    }

    @ViewBuilder private var usage: some View {
        let tracking = UserDefaults.standard.object(forKey: ScreenTimeStore.enabledKey) as? Bool ?? true
        VStack(alignment: .leading, spacing: 6) {
            if !tracking {
                metric("Browsing today", "Tracking is off")
            } else {
                let used = screenTime.total(on: Date())
                if limits.enabled, limits.dailyMinutes > 0 {
                    let allowance = TimeInterval(limits.dailyMinutes) * 60
                    metric("Browsing today", "\(ScreenTimeStore.format(used)) of \(ScreenTimeStore.format(allowance))")
                    HUDGauge(value: used / allowance, color: used >= allowance ? HUD.amber : HUD.cyan)
                } else {
                    metric("Browsing today", ScreenTimeStore.format(used))
                    Text("NO DAILY LIMIT SET").font(HUD.micro(9)).foregroundStyle(HUD.textFaint)
                }
            }
        }
    }

    private func metric(_ name: String, _ value: String) -> some View {
        HStack {
            Text(name.uppercased()).font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textFaint)
            Spacer(minLength: 8)
            Text(value).font(HUD.micro(12)).monospacedDigit().foregroundStyle(HUD.text)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Reading queue

struct ReadingQueuePanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @State private var query = ""
    @State private var pasted = ""

    var body: some View {
        let items = workspace.readingQueue(profileID: state.currentProfileID, query: query)
        let all = workspace.readingQueue(profileID: state.currentProfileID)
        HUDPanel(code: "04", title: "Reading Queue") {
            Text("\(all.filter { !$0.isCompleted }.count) UNREAD").font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint)
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Button("SAVE CURRENT PAGE") { state.saveCurrentPageToReadingQueue() }
                        .buttonStyle(HUDButtonStyle())
                        .disabled(state.selectedTab?.url == nil)
                }
                field("Paste a URL and press Return", text: $pasted, id: "briefing-reading-url") {
                    let text = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let url = URLParser.url(from: text), state.saveToReadingQueue(url, title: "") else { return }
                    pasted = ""
                }
                if !all.isEmpty { field("Search the queue", text: $query, id: "briefing-reading-search", symbol: "magnifyingglass") {} }
                if all.isEmpty {
                    HUDNote(symbol: "book", text: "Nothing saved. Pages you save on purpose appear here; ArcX never adds tabs by itself.")
                } else if items.isEmpty {
                    HUDNote(symbol: "magnifyingglass", text: "No saved pages match “\(query)”.")
                }
                ForEach(items.prefix(12)) { item in
                    HStack(spacing: 10) {
                        Button { workspace.setCompleted(item, !item.isCompleted) } label: {
                            Image(systemName: item.isCompleted ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 14)).foregroundStyle(item.isCompleted ? HUD.green : HUD.cyan)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(item.isCompleted ? "Mark unread: \(item.title)" : "Mark read: \(item.title)")
                        VStack(alignment: .leading, spacing: 1) {
                            Text(item.title).font(.system(size: 13))
                                .foregroundStyle(item.isCompleted ? HUD.textFaint : HUD.text)
                                .strikethrough(item.isCompleted)
                                .lineLimit(1)
                            Text("\(item.source.uppercased()) · SAVED \(item.savedAt.formatted(.dateTime.month(.abbreviated).day()).uppercased())")
                                .font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint).lineLimit(1)
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { state.openSaved(item.url) }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction(.default) { state.openSaved(item.url) }
                        Spacer(minLength: 4)
                        Button { workspace.removeReading(item) } label: {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(HUD.textFaint)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(item.title)")
                    }
                }
            }
        }
    }

    private func field(_ prompt: String, text: Binding<String>, id: String, symbol: String = "link",
                       onSubmit: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(HUD.textFaint)
            TextField(prompt, text: text).textFieldStyle(.plain).font(.system(size: 12.5)).foregroundStyle(HUD.text)
                .onSubmit(onSubmit)
                .accessibilityIdentifier(id)
        }
        .padding(.horizontal, 10).frame(height: 30)
        .overlay(Rectangle().strokeBorder(HUD.line, lineWidth: 0.5))
    }
}

// MARK: - Your day

struct DayPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var agenda: DayAgenda

    var body: some View {
        HUDPanel(code: "05", title: "Your Day", accent: HUD.violet) {
            if let at = agenda.loadedAt {
                Text("UPDATED " + at.formatted(date: .omitted, time: .shortened).uppercased())
                    .font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint)
            }
        } content: {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(DayAgenda.Source.allCases) { source in sourceView(source) }
                Text("ONLY SOURCES YOU TURN ON ARE READ. THEY STAY ON THIS MAC.")
                    .font(HUD.micro(9)).foregroundStyle(HUD.textFaint)
            }
        }
    }

    private func isOn(_ source: DayAgenda.Source) -> Bool {
        source == .calendar ? state.briefing.calendarOn : state.briefing.remindersOn
    }

    private func sourceView(_ source: DayAgenda.Source) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: source.symbol).font(.system(size: 11)).foregroundStyle(HUD.violet)
                Text(source.rawValue.uppercased()).font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textDim)
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(get: { isOn(source) }, set: { state.setAgendaSource(source, on: $0) }))
                    .labelsHidden().toggleStyle(.switch).controlSize(.mini)
                    .accessibilityLabel("Show \(source.rawValue) in the briefing")
            }
            switch agenda.phases[source] ?? .off {
            case .off:
                HUDNote(symbol: "power", text: "Off. Turn on to show today's \(source == .calendar ? "events" : "reminders") from this Mac.")
            case .needsAccess:
                HUDNote(symbol: "lock", text: "ArcX needs your permission to read \(source.rawValue).", color: HUD.amber)
                Button("ALLOW ACCESS") { Task { await state.requestAgendaAccess(source) } }
                    .buttonStyle(HUDButtonStyle(tint: HUD.amber))
            case .denied:
                HUDNote(symbol: "lock.slash", text: "Access is off. Allow ArcX in System Settings › Privacy & Security.", color: HUD.amber)
            case .loading:
                HUDNote(symbol: "hourglass", text: "Loading…")
            case .failed(let message):
                HUDNote(symbol: "exclamationmark.triangle", text: message, color: HUD.amber)
            case .ready:
                let entries = agenda.entries[source] ?? []
                if entries.isEmpty {
                    HUDNote(symbol: "checkmark.circle", text: source == .calendar ? "No events today." : "No reminders due today.",
                            color: HUD.green)
                }
                ForEach(entries) { entry in
                    HStack(spacing: 10) {
                        Text(entry.allDay ? "ALL DAY" : (entry.start?.formatted(date: .omitted, time: .shortened) ?? "—"))
                            .font(HUD.micro(10.5)).foregroundStyle(HUD.violet).frame(width: 62, alignment: .leading)
                        Text(entry.title).font(.system(size: 13)).foregroundStyle(HUD.text).lineLimit(1)
                        Spacer(minLength: 4)
                        if !entry.list.isEmpty {
                            Text(entry.list.uppercased()).font(HUD.micro(9)).foregroundStyle(HUD.textFaint).lineLimit(1)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Notes

struct NotesPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore

    var body: some View {
        let profile = state.currentProfileID
        let openKeys = Set(state.spaces.filter { $0.profileID == profile }.flatMap { $0.allTabs }.compactMap { PageIdentity.key($0.url) })
        let relevant = workspace.searchNotes("", profileID: profile, limit: 200).filter { openKeys.contains($0.key) }.prefix(4)
        HUDPanel(code: "06", title: "Notes", accent: HUD.violet) {
            Button("NOTE THIS PAGE") { state.beginNote() }
                .buttonStyle(HUDButtonStyle(tint: HUD.violet))
                .disabled(PageIdentity.key(state.selectedTab?.url) == nil)
        } content: {
            VStack(alignment: .leading, spacing: 10) {
                if relevant.isEmpty {
                    HUDNote(symbol: "note.text", text: "No notes on the pages you have open.")
                }
                ForEach(Array(relevant)) { note in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(note.text).font(.system(size: 13)).foregroundStyle(HUD.text).lineLimit(3)
                        Text(note.pageTitle.uppercased()).font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { state.openSaved(note.url) }
                    .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

// MARK: - Intelligence feed

struct FeedPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var feeds: FeedService
    @State private var managing = false
    @State private var address = ""
    @State private var addError: String?

    var body: some View {
        let sources = workspace.data.feeds
        let items = workspace.feedItems(limit: 20)
        HUDPanel(code: "07", title: "Intelligence Feed") {
            HStack(spacing: 8) {
                if !feeds.loading.isEmpty { ProgressView().controlSize(.mini).accessibilityLabel("Refreshing feeds") }
                Button(managing ? "DONE" : "FEEDS") { managing.toggle() }.buttonStyle(HUDButtonStyle())
                    .accessibilityIdentifier("briefing-manage-feeds")
                Button {
                    state.refreshBriefingData(force: true)
                } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(HUDButtonStyle())
                .disabled(sources.isEmpty)
                .help("Refresh now. Feeds you added are fetched when this opens if their data is older than 30 minutes.")
                .accessibilityLabel("Refresh feeds")
            }
        } content: {
            VStack(alignment: .leading, spacing: 12) {
                if managing { manage(sources) }
                if sources.isEmpty {
                    HUDNote(symbol: "dot.radiowaves.left.and.right",
                            text: "No feeds yet. Add an RSS or Atom address under FEEDS. ArcX only contacts feeds you add, and only when this briefing opens or you refresh.")
                } else if items.isEmpty {
                    if feeds.loading.isEmpty {
                        HUDNote(symbol: "tray", text: "No articles yet. Refresh, or check the feed address.")
                    } else {
                        HUDNote(symbol: "hourglass", text: "Loading articles…")
                    }
                }
                ForEach(items) { item in row(item) }
            }
        }
    }

    private func row(_ item: FeedItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 13)).foregroundStyle(HUD.text).lineLimit(2)
                HStack(spacing: 6) {
                    Text(item.source.uppercased()).lineLimit(1)
                    if let date = item.published { Text("· " + HUDFormat.relative(date).uppercased()) }
                }
                .font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint)
            }
            Spacer(minLength: 8)
            Button { state.saveToReadingQueue(item.link, title: item.title) } label: {
                Image(systemName: "bookmark").font(.system(size: 11)).foregroundStyle(HUD.cyan)
            }
            .buttonStyle(.plain)
            .help("Save to Reading Queue")
            .accessibilityLabel("Save to Reading Queue: \(item.title)")
            Menu {
                Button("Open in New Tab") { state.hideBriefing(); state.open(item.link, inNewTab: true) }
                Button("Open in Current Tab") { state.hideBriefing(); state.open(item.link, inNewTab: false) }
                    .disabled(state.selectedTab == nil)
            } label: {
                Image(systemName: "arrow.up.right.square").font(.system(size: 11)).foregroundStyle(HUD.cyan)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Open the article")
            .accessibilityLabel("Open: \(item.title)")
        }
    }

    private func manage(_ sources: [FeedSource]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "plus").font(.system(size: 10)).foregroundStyle(HUD.textFaint)
                TextField("Feed address (RSS or Atom), then Return", text: $address)
                    .textFieldStyle(.plain).font(.system(size: 12.5)).foregroundStyle(HUD.text)
                    .onSubmit(add)
                    .accessibilityIdentifier("briefing-feed-field")
            }
            .padding(.horizontal, 10).frame(height: 30)
            .overlay(Rectangle().strokeBorder(HUD.line, lineWidth: 0.5))
            if let addError { HUDNote(symbol: "exclamationmark.triangle", text: addError, color: HUD.amber) }
            ForEach(sources) { feed in
                HStack(spacing: 8) {
                    Text(feed.displayName).font(.system(size: 12.5)).foregroundStyle(HUD.text).lineLimit(1)
                    Text(feed.url.absoluteString).font(HUD.micro(9.5)).foregroundStyle(HUD.textFaint).lineLimit(1)
                    Spacer(minLength: 4)
                    Button { workspace.removeFeed(feed) } label: {
                        Image(systemName: "minus.circle").font(.system(size: 11)).foregroundStyle(HUD.amber)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove feed \(feed.displayName)")
                }
            }
            Rectangle().fill(HUD.line).frame(height: 0.5)
        }
    }

    private func add() {
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let candidate = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: candidate), let feed = workspace.addFeed(url) else {
            addError = "That isn't a new web address (http or https)."
            return
        }
        addError = nil
        address = ""
        feeds.refresh(feed, store: workspace)
    }
}
