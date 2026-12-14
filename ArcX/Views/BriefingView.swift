import SwiftUI
import AppKit

// MARK: - Model

private enum BTab: String, CaseIterable, Identifiable {
    case today = "Today", resume = "Continue", reading = "Reading", feed = "Feed", notes = "Notes", day = "Day"
    var id: String { rawValue }
}

private struct BAction: Identifiable {
    let id = UUID()
    let symbol: String
    let label: String
    let run: () -> Void
}

private struct BRow: Identifiable {
    enum Icon {
        case symbol(String, Color)
        case tab(BrowserTab)
        case page(url: URL, favicon: URL?, title: String, custom: String?, customColor: String?)
        case space(Space)
    }
    let id: String
    var icon: Icon
    var title: String
    var subtitle: String?
    var trailing: String?
    var badge: String?
    var actions: [BAction] = []
    var run: (() -> Void)?
}

private struct BSection: Identifiable {
    let id: String
    var title: String?
    var rows: [BRow]
}

// MARK: - View

/// The Morning Briefing: a launcher-style card. A field that searches and captures, a row of
/// category pills, and a list of rows. Everything shown is read from this Mac (tabs, Archive,
/// Screen Time, Focus, saved items) or from sources the user added.
struct BriefingView: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var feeds: FeedService
    @ObservedObject var agenda: DayAgenda
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var screenTime: ScreenTimeStore

    @State private var query = ""
    @State private var tab: BTab = .today
    @State private var highlighted = 0
    @FocusState private var focused: Bool

    var body: some View {
        GeometryReader { proxy in
            let width = min(680, max(420, proxy.size.width - 48))
            let height = min(600, max(320, proxy.size.height - 48))
            ZStack {
                Color.black.opacity(0.18)
                    .contentShape(Rectangle())
                    .onTapGesture { state.hideBriefing() }
                    .accessibilityHidden(true)

                VStack(spacing: 0) {
                    field
                    pills
                    Divider().opacity(0.5).padding(.horizontal, 20)
                    TimelineView(.periodic(from: .now, by: focus.isActive() ? 30 : 3600)) { context in
                        list(now: context.date)
                    }
                }
                .frame(width: width, height: height)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 32, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.28), radius: 40, y: 18)

                Button("Close Briefing") { state.hideBriefing() }
                    .keyboardShortcut(.escape, modifiers: [])
                    .frame(width: 0, height: 0).opacity(0).accessibilityHidden(true)
            }
        }
        .onAppear { focused = true }
        .onChange(of: query) { highlighted = 0 }
        .onChange(of: tab) { highlighted = 0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Morning Briefing")
        .accessibilityIdentifier("briefing")
    }

    // MARK: Field and pills

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 22, weight: .regular)).foregroundStyle(.secondary)
            TextField("\(HUDFormat.greeting(hour: Calendar.current.component(.hour, from: Date()))) — search or capture", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .light))
                .focused($focused)
                .onSubmit { activate() }
                .onKeyPress(.downArrow) { move(1); return .handled }
                .onKeyPress(.upArrow) { move(-1); return .handled }
                .accessibilityIdentifier("briefing-field")
            Text(Date(), format: .dateTime.hour().minute())
                .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
            Button { state.hideBriefing() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 18)).foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Close  Esc")
            .accessibilityLabel("Close Morning Briefing")
        }
        .padding(.horizontal, 22)
        .frame(height: 70)
    }

    private var pills: some View {
        HStack(spacing: 8) {
            ForEach(BTab.allCases) { item in
                let selected = item == tab && query.isEmpty
                Button { tab = item; query = "" } label: {
                    Text(item.rawValue)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected ? Color.black.opacity(0.82) : Color.primary.opacity(0.62))
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .background(Capsule().fill(selected ? Color.white.opacity(0.88) : Color.white.opacity(0.22)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("briefing-pill-\(item.rawValue)")
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
    }

    // MARK: List

    private func list(now: Date) -> some View {
        let sections = self.sections(now: now)
        let flat = sections.flatMap(\.rows)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if flat.isEmpty {
                        Text(query.isEmpty ? "Nothing here yet." : "No results for “\(query)”.")
                            .font(.system(size: 14)).foregroundStyle(.secondary)
                            .padding(.horizontal, 22).padding(.vertical, 24)
                    }
                    ForEach(sections) { section in
                        if let title = section.title {
                            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 4)
                        }
                        ForEach(section.rows) { row in
                            let index = flat.firstIndex { $0.id == row.id } ?? 0
                            RowView(row: row, highlighted: index == highlighted)
                                .id(row.id)
                                .onTapGesture { highlighted = index; row.run?() }
                                .onHover { if $0 { highlighted = index } }
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 8)
            }
            .onChange(of: highlighted) {
                if flat.indices.contains(highlighted) { proxy.scrollTo(flat[highlighted].id) }
            }
        }
        .onKeyPress(.return) { activate(); return .handled }
        .accessibilityIdentifier("briefing-list")
    }

    private func move(_ delta: Int) {
        let count = sections(now: Date()).flatMap(\.rows).count
        guard count > 0 else { return }
        highlighted = (highlighted + delta + count) % count
    }

    private func activate() {
        let flat = sections(now: Date()).flatMap(\.rows)
        guard flat.indices.contains(highlighted) else { return }
        flat[highlighted].run?()
    }

    // MARK: Content

    private var profile: UUID? { state.currentProfileID }

    private func close(_ work: @escaping () -> Void) -> () -> Void {
        { state.hideBriefing(); work() }
    }

    private func sections(now: Date) -> [BSection] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !needle.isEmpty { return searchSections(needle) }
        switch tab {
        case .today: return todaySections(now: now)
        case .resume: return resumeSections()
        case .reading: return readingSections(query: "")
        case .feed: return feedSections()
        case .notes: return noteSections(query: "")
        case .day: return daySections()
        }
    }

    // Today: focus, priorities, what needs attention, and the day's numbers.
    private func todaySections(now: Date) -> [BSection] {
        var result: [BSection] = []

        // Pick up: the page you were on, the thing you have put off longest, your usual sites.
        var pickUp: [BRow] = []
        if let last = TabTools.search("", in: state.spaces, profileID: profile, limit: 3).first(where: { $0.tab !== state.selectedTab }) {
            var row = tabRow(last)
            row.subtitle = "Resume · " + last.space.name
            pickUp.append(row)
        }
        if let next = BriefingInsights.readNext(workspace.readingQueue(profileID: profile)) {
            pickUp.append(BRow(id: "read-next", icon: .symbol("book", HUD.cyan), title: next.title,
                               subtitle: "Read next · saved \(HUDFormat.relative(next.savedAt))", badge: "Read",
                               run: close { state.openSaved(next.url) }))
        }
        if !pickUp.isEmpty { result.append(BSection(id: "pickup", title: "Pick up", rows: pickUp)) }

        let openHosts = Set(state.allTabs.compactMap { $0.url?.siteHost })
        let usual = BriefingInsights.usualSites(history: state.history, now: now, excluding: openHosts)
        if !usual.isEmpty {
            result.append(BSection(id: "usual", title: "Your usual sites", rows: usual.map { site in
                BRow(id: "usual-\(site.host)", icon: .page(url: site.home, favicon: nil, title: site.host, custom: nil, customColor: nil),
                     title: site.host, subtitle: "\(site.visits) visits this month · not open", badge: "Open",
                     run: close { state.open(site.home, inNewTab: true) })
            }))
        }

        let priorities = workspace.priorities(profileID: profile)
        var priorityRows = priorities.map { item in
            BRow(id: "prio-\(item.id)", icon: .symbol("flag.fill", HUD.cyan), title: item.text, subtitle: BriefingInsights.carryOver(since: item.createdAt, now: now) ?? "Priority",
                 actions: [BAction(symbol: "checkmark.circle", label: "Mark done: \(item.text)") { workspace.setDone(item, true) },
                           BAction(symbol: "xmark", label: "Remove priority") { workspace.removeCapture(item) }],
                 run: { workspace.setDone(item, true) })
        }
        if priorityRows.isEmpty {
            priorityRows = [BRow(id: "prio-empty", icon: .symbol("flag", .secondary), title: "No priorities yet",
                                 subtitle: "Type one above and choose “Add as priority”")]
        }
        result.append(BSection(id: "priorities", title: "Today's priorities", rows: priorityRows))

        var attention: [BRow] = []
        let extras = state.duplicateTabGroups().reduce(0) { $0 + $1.extras.count }
        if extras > 0 {
            attention.append(BRow(id: "attention-dupes", icon: .symbol("exclamationmark.triangle.fill", HUD.amber),
                                  title: "\(extras) duplicate tab\(extras == 1 ? "" : "s") open", subtitle: "Review before closing",
                                  badge: "Review", run: { state.confirmCloseDuplicates() }))
        }
        let stale = state.staleTabList(now: now).count
        if stale > 0 {
            attention.append(BRow(id: "attention-stale", icon: .symbol("clock.badge.exclamationmark", HUD.amber),
                                  title: "\(stale) tab\(stale == 1 ? "" : "s") untouched for a week",
                                  subtitle: "Archive them; you can reopen any from Closed", badge: "Review",
                                  run: { state.confirmArchiveStaleTabs() }))
        }
        switch limits.verdict(host: nil, store: screenTime) {
        case .approaching(let remaining, _):
            attention.append(BRow(id: "attention-limit", icon: .symbol("hourglass", HUD.amber), title: "Close to today's browsing limit",
                                  subtitle: "\(ScreenTimeStore.format(remaining)) left"))
        case .reached:
            attention.append(BRow(id: "attention-limit", icon: .symbol("hourglass", HUD.amber), title: "Today's browsing limit is reached"))
        case .ok: break
        }
        for feed in workspace.data.feeds {
            if let error = workspace.cache(for: feed)?.error {
                attention.append(BRow(id: "attention-feed-\(feed.id)", icon: .symbol("dot.radiowaves.left.and.right", HUD.amber),
                                      title: feed.displayName, subtitle: error))
            }
        }
        if !attention.isEmpty { result.append(BSection(id: "attention", title: "Needs attention", rows: attention)) }

        var focusRows: [BRow] = []
        if focus.isActive() {
            let left = focus.remaining(at: now).map { ScreenTimeStore.format($0) + " left" } ?? "until you end it"
            focusRows.append(BRow(id: "focus-end", icon: .symbol("scope", HUD.cyan), title: "Focus is on", subtitle: left,
                                  badge: "End", run: { state.endFocus() }))
        } else {
            focusRows.append(BRow(id: "briefing-start-focus", icon: .symbol("scope", HUD.cyan), title: "Start Focus",
                                  subtitle: "25 minutes · your listed sites are held back", badge: "Run", run: { state.startFocus(minutes: 25) }))
            focusRows.append(BRow(id: "focus-50", icon: .symbol("scope", HUD.cyan), title: "Start Focus",
                                  subtitle: "50 minutes", badge: "Run", run: { state.startFocus(minutes: 50) }))
        }
        result.append(BSection(id: "focus", title: "Focus", rows: focusRows))

        let mine = state.spaces.filter { $0.profileID == profile }
        let tabCount = mine.reduce(0) { $0 + $1.allTabs.count }
        let loaded = mine.flatMap(\.allTabs).filter { $0.webView != nil }.count
        var numbers: [BRow] = [
            BRow(id: "n-tabs", icon: .symbol("square.stack", HUD.cyan), title: "\(tabCount) tab\(tabCount == 1 ? "" : "s") open",
                 subtitle: "\(mine.count) Space\(mine.count == 1 ? "" : "s") · \(loaded) loaded", run: { tab = .resume })
        ]
        let unread = workspace.readingQueue(profileID: profile).filter { !$0.isCompleted }.count
        numbers.append(BRow(id: "n-read", icon: .symbol("book", HUD.cyan), title: "\(unread) saved to read",
                            subtitle: "Reading queue", run: { tab = .reading }))
        let tracking = UserDefaults.standard.object(forKey: ScreenTimeStore.enabledKey) as? Bool ?? true
        if tracking {
            let used = screenTime.total(on: now)
            var detail = "No daily limit"
            if limits.enabled, limits.dailyMinutes > 0 {
                let allowance = TimeInterval(limits.dailyMinutes) * 60
                detail = used < allowance ? "\(ScreenTimeStore.format(allowance - used)) left of \(ScreenTimeStore.format(allowance))" : "Limit reached"
            }
            var context: [String] = [detail]
            if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now), screenTime.total(on: yesterday) > 0 {
                context.append("yesterday \(ScreenTimeStore.format(screenTime.total(on: yesterday)))")
            }
            if let top = screenTime.sites(on: now, limit: 1).first { context.append("most on \(top.host)") }
            numbers.append(BRow(id: "n-time", icon: .symbol("clock", HUD.cyan), title: "\(ScreenTimeStore.format(used)) browsing today",
                                subtitle: context.joined(separator: " · ")))
        }
        if case .ready = agenda.phases[.calendar], let events = agenda.entries[.calendar], !events.isEmpty {
            numbers.append(BRow(id: "n-cal", icon: .symbol("calendar", HUD.cyan), title: "\(events.count) event\(events.count == 1 ? "" : "s") today",
                                subtitle: events.first.map { $0.title }, run: { tab = .day }))
        }
        result.append(BSection(id: "numbers", title: "Today", rows: numbers))
        return result
    }

    // Continue: recent Spaces, open tabs, Archive, saved sessions.
    private func resumeSections() -> [BSection] {
        var result: [BSection] = []
        let ranked = state.spaces.filter { $0.profileID == profile }.sorted {
            ($0.allTabs.map(\.lastActive).max() ?? .distantPast) > ($1.allTabs.map(\.lastActive).max() ?? .distantPast)
        }.prefix(4)
        result.append(BSection(id: "spaces", title: "Spaces", rows: ranked.map { space in
            BRow(id: "space-\(space.id)", icon: .space(space), title: space.name,
                 subtitle: "\(space.allTabs.count) tabs" + (space.id == state.currentSpace?.id ? " · current" : ""),
                 run: close { state.selectSpace(space) })
        }))
        let hits = TabTools.search("", in: state.spaces, profileID: profile, limit: 6)
        result.append(BSection(id: "tabs", title: "Open tabs", rows: hits.map(tabRow)))
        let archived = state.archivedTabs.prefix(5)
        result.append(BSection(id: "archive", title: "Closed", rows: archived.map(archiveRow)))
        var sessionRows = workspace.sessions(profileID: profile).map { session in
            BRow(id: "session-\(session.id)", icon: .symbol("square.stack.3d.up", HUD.violet), title: session.name,
                 subtitle: "\(session.entries.count) tabs · saved session", trailing: HUDFormat.relative(session.savedAt), badge: "Restore",
                 actions: [BAction(symbol: "trash", label: "Delete session \(session.name)") { workspace.deleteSession(session) }],
                 run: close { state.restoreSession(session) })
        }
        sessionRows.append(BRow(id: "session-new", icon: .symbol("plus", .secondary), title: "Save this Space as a session…",
                                subtitle: "Reopen its tabs together later", run: { state.sessionNameDraft = state.currentSpace?.name ?? "" }))
        result.append(BSection(id: "sessions", title: "Saved sessions", rows: sessionRows))
        return result.filter { !$0.rows.isEmpty }
    }

    private func readingSections(query: String) -> [BSection] {
        var rows: [BRow] = []
        if let page = state.selectedTab?.url, PageIdentity.key(page) != nil {
            rows.append(BRow(id: "read-current", icon: .symbol("plus.circle", HUD.cyan), title: "Save the current page",
                             subtitle: state.selectedTab?.displayTitle, badge: "Save", run: { state.saveCurrentPageToReadingQueue() }))
        }
        let items = workspace.readingQueue(profileID: profile, query: query)
        rows += items.prefix(20).map { item in
            BRow(id: "read-\(item.id)", icon: .symbol(item.isCompleted ? "checkmark.circle.fill" : "book", item.isCompleted ? HUD.green : HUD.cyan),
                 title: item.title, subtitle: item.source + (item.isCompleted ? " · read" : ""),
                 trailing: HUDFormat.relative(item.savedAt),
                 actions: [BAction(symbol: item.isCompleted ? "arrow.uturn.backward" : "checkmark.circle",
                                   label: item.isCompleted ? "Mark unread: \(item.title)" : "Mark read: \(item.title)") { workspace.setCompleted(item, !item.isCompleted) },
                           BAction(symbol: "trash", label: "Remove \(item.title)") { workspace.removeReading(item) }],
                 run: close { state.openSaved(item.url) })
        }
        if items.isEmpty && query.isEmpty {
            rows.append(BRow(id: "read-empty", icon: .symbol("book", .secondary), title: "Nothing saved",
                             subtitle: "Pages you save on purpose appear here. Paste a URL above to add one."))
        }
        return [BSection(id: "reading", title: nil, rows: rows)]
    }

    private func feedSections() -> [BSection] {
        var result: [BSection] = []
        let sources = workspace.data.feeds
        var items = workspace.feedItems(limit: 20).map { item in
            BRow(id: "feed-\(item.feedID)-\(item.id)", icon: .symbol("newspaper", HUD.cyan), title: item.title,
                 subtitle: item.source, trailing: item.published.map { HUDFormat.relative($0) },
                 actions: [BAction(symbol: "bookmark", label: "Save to Reading Queue: \(item.title)") { state.saveToReadingQueue(item.link, title: item.title) },
                           BAction(symbol: "arrow.up.forward.app", label: "Open in current tab") { state.hideBriefing(); state.open(item.link, inNewTab: false) }],
                 run: close { state.open(item.link, inNewTab: true) })
        }
        if sources.isEmpty {
            items = [BRow(id: "feed-none", icon: .symbol("dot.radiowaves.left.and.right", .secondary), title: "No feeds yet",
                          subtitle: "Paste an RSS or Atom address above and choose “Add feed”. ArcX only contacts feeds you add.")]
        } else if items.isEmpty {
            items = [BRow(id: "feed-wait", icon: .symbol("hourglass", .secondary),
                          title: feeds.loading.isEmpty ? "No articles yet" : "Loading articles…", subtitle: nil)]
        }
        result.append(BSection(id: "articles", title: nil, rows: items))
        var manage: [BRow] = sources.map { feed in
            BRow(id: "source-\(feed.id)", icon: .symbol("link", .secondary), title: feed.displayName, subtitle: feed.url.absoluteString,
                 actions: [BAction(symbol: "minus.circle", label: "Remove feed \(feed.displayName)") { workspace.removeFeed(feed) }])
        }
        if !sources.isEmpty {
            manage.append(BRow(id: "feed-refresh", icon: .symbol("arrow.clockwise", HUD.cyan), title: "Refresh now",
                               subtitle: "Feeds are also refreshed when this opens and their data is over 30 minutes old",
                               badge: "Run", run: { state.refreshBriefingData(force: true) }))
        }
        if !manage.isEmpty { result.append(BSection(id: "sources", title: "Your feeds", rows: manage)) }
        return result
    }

    private func noteSections(query: String) -> [BSection] {
        var rows: [BRow] = []
        if PageIdentity.key(state.selectedTab?.url) != nil {
            rows.append(BRow(id: "note-new", icon: .symbol("note.text.badge.plus", HUD.cyan), title: "Add a note to this page",
                             subtitle: state.selectedTab?.displayTitle, badge: "Add", run: close { state.beginNote() }))
        }
        rows += workspace.searchNotes(query, profileID: profile, limit: 20).map { note in
            BRow(id: "note-\(note.id)", icon: .symbol("note.text", HUD.violet), title: note.text.split(separator: "\n").first.map(String.init) ?? note.text,
                 subtitle: note.pageTitle, trailing: HUDFormat.relative(note.updatedAt),
                 actions: [BAction(symbol: "pencil", label: "Edit note") { state.editNote(note) },
                           BAction(symbol: "trash", label: "Delete note") { workspace.deleteNote(note) }],
                 run: close { state.openSaved(note.url) })
        }
        return [BSection(id: "notes", title: nil, rows: rows)]
    }

    private func daySections() -> [BSection] {
        var result: [BSection] = []
        for source in DayAgenda.Source.allCases {
            let on = source == .calendar ? state.briefing.calendarOn : state.briefing.remindersOn
            let phase = agenda.phases[source] ?? .off
            var rows: [BRow] = []
            let status: String
            switch phase {
            case .off: status = "Off · reads nothing"
            case .needsAccess: status = "Needs your permission"
            case .denied: status = "Access is off in System Settings › Privacy & Security"
            case .loading: status = "Loading…"
            case .failed(let message): status = message
            case .ready: status = (agenda.entries[source] ?? []).isEmpty ? (source == .calendar ? "No events today" : "No reminders due today") : "From \(source.rawValue) on this Mac"
            }
            rows.append(BRow(id: "day-\(source.rawValue)", icon: .symbol(source.symbol, HUD.violet),
                             title: source.rawValue, subtitle: status, badge: on ? "On" : "Turn on",
                             run: { state.setAgendaSource(source, on: !on) }))
            if case .ready = phase {
                rows += (agenda.entries[source] ?? []).map { entry in
                    BRow(id: "day-\(source.rawValue)-\(entry.id)", icon: .symbol(source.symbol, .secondary), title: entry.title,
                         subtitle: entry.list.isEmpty ? nil : entry.list,
                         trailing: entry.allDay ? "All day" : entry.start?.formatted(date: .omitted, time: .shortened))
                }
            }
            result.append(BSection(id: "day-\(source.rawValue)", title: nil, rows: rows))
        }
        return result
    }

    // Search across everything, plus capture of whatever was typed.
    private func searchSections(_ text: String) -> [BSection] {
        var result: [BSection] = []
        var capture: [BRow] = []
        if let url = URLParser.url(from: text), PageIdentity.key(url) != nil {
            capture.append(BRow(id: "cap-read", icon: .symbol("book", HUD.cyan), title: "Save to Reading Queue",
                                subtitle: url.absoluteString, badge: "Save", run: { state.saveToReadingQueue(url, title: "") ; query = "" }))
            capture.append(BRow(id: "cap-feed", icon: .symbol("dot.radiowaves.left.and.right", HUD.cyan), title: "Add as a feed",
                                subtitle: url.absoluteString, badge: "Add", run: {
                if let feed = workspace.addFeed(url) { feeds.refresh(feed, store: workspace); state.showNotice("Feed added") } else { state.showNotice("That feed is already added") }
                query = ""
            }))
        }
        capture.append(BRow(id: "cap-priority", icon: .symbol("flag.fill", HUD.cyan), title: "Add as priority", subtitle: text, badge: "Add",
                            run: { state.quickCapture(.priority, text: text); query = ""; tab = .today }))
        capture.append(BRow(id: "cap-task", icon: .symbol("checkmark.circle", HUD.cyan), title: "Add as task", subtitle: text, run: { state.quickCapture(.task, text: text); query = "" }))
        capture.append(BRow(id: "cap-note", icon: .symbol("note.text", HUD.cyan), title: "Save as note", subtitle: text, run: { state.quickCapture(.note, text: text); query = "" }))

        var web: [BRow] = []
        if let url = URLParser.url(from: text) {
            web.append(BRow(id: "web-open", icon: .symbol("arrow.up.right", HUD.cyan), title: "Open \(url.host() ?? url.absoluteString)",
                            subtitle: url.absoluteString, badge: "Open", run: close { state.open(url, inNewTab: true) }))
        }
        web.append(BRow(id: "web-search", icon: .symbol("magnifyingglass", HUD.cyan), title: "Search the web for “\(text)”",
                        subtitle: SearchEngine.current.name, badge: "Search",
                        run: close { state.open(URLParser.searchURL(for: text), inNewTab: true) }))
        let hits = TabTools.search(text, in: state.spaces, profileID: profile, limit: 5)
        if URLParser.url(from: text) != nil { result.append(BSection(id: "s-web", title: "Go to", rows: web)) }
        result.append(BSection(id: "s-tabs", title: "Open tabs", rows: hits.map(tabRow)))
        let needle = text.lowercased()
        let archived = state.archivedTabs.filter { $0.title.lowercased().contains(needle) || $0.url.absoluteString.lowercased().contains(needle) }.prefix(4)
        result.append(BSection(id: "s-archive", title: "Closed", rows: archived.map(archiveRow)))
        result += readingSections(query: text).map { BSection(id: "s-" + $0.id, title: "Reading Queue", rows: $0.rows.filter { !$0.id.hasPrefix("read-current") && !$0.id.hasPrefix("read-empty") }) }
        result += noteSections(query: text).map { BSection(id: "s-" + $0.id, title: "Notes", rows: $0.rows.filter { $0.id != "note-new" }) }
        let feedHits = workspace.feedItems(limit: 60).filter { $0.title.lowercased().contains(needle) }.prefix(4)
        result.append(BSection(id: "s-feed", title: "Feed", rows: feedHits.map { item in
            BRow(id: "sf-\(item.id)", icon: .symbol("newspaper", HUD.cyan), title: item.title, subtitle: item.source,
                 trailing: item.published.map { HUDFormat.relative($0) }, run: close { state.open(item.link, inNewTab: true) })
        }))
        let captured = workspace.captures(profileID: profile, query: text).filter { $0.kind != .link }.prefix(4)
        result.append(BSection(id: "s-cap", title: "Captured", rows: captured.map { item in
            BRow(id: "sc-\(item.id)", icon: .symbol(item.kind.symbol, HUD.cyan), title: item.text, subtitle: item.kind.label)
        }))
        if URLParser.url(from: text) == nil { result.append(BSection(id: "s-web", title: "Web", rows: web)) }
        result.append(BSection(id: "s-new", title: "Capture “\(text)”", rows: capture))
        return result.filter { !$0.rows.isEmpty }
    }

    private func tabRow(_ hit: TabHit) -> BRow {
        BRow(id: "tab-\(hit.tab.id)", icon: .tab(hit.tab), title: hit.tab.displayTitle,
             subtitle: hit.space.name + (hit.tab.isPinned ? " · Pinned" : "") + " · Open",
             trailing: HUDFormat.relative(hit.tab.lastActive), run: close { withAnimation(DS.Motion.quick) { state.select(hit.tab) } })
    }

    private func archiveRow(_ item: ArchivedTab) -> BRow {
        BRow(id: "arch-\(item.id)", icon: .page(url: item.url, favicon: item.faviconURL, title: item.title, custom: item.customIcon, customColor: item.customIconColor),
             title: item.customTitle ?? item.title, subtitle: item.spaceName + " · Closed", trailing: HUDFormat.relative(item.archivedAt),
             badge: "Reopen", run: close { state.restoreArchived(item) })
    }
}

// MARK: - Row

private struct RowView: View {
    let row: BRow
    let highlighted: Bool

    var body: some View {
        HStack(spacing: 12) {
            icon.frame(width: 38, height: 38)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(.system(size: 15, weight: .medium)).lineLimit(1).truncationMode(.tail)
                if let subtitle = row.subtitle {
                    Text(subtitle).font(.system(size: 12.5)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                }
            }
            Spacer(minLength: 8)
            if highlighted {
                ForEach(row.actions) { action in
                    Button(action: action.run) {
                        Image(systemName: action.symbol).font(.system(size: 13, weight: .medium))
                            .frame(width: 28, height: 28).contentShape(Circle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help(action.label)
                    .accessibilityLabel(action.label)
                }
            }
            if let trailing = row.trailing {
                Text(trailing).font(.system(size: 12.5)).foregroundStyle(.tertiary).lineLimit(1)
            }
            if let badge = row.badge, highlighted || row.trailing == nil {
                Text(badge).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.black.opacity(0.78))
                    .padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(Color.white.opacity(0.85)))
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(highlighted ? Color.primary.opacity(0.10) : Color.clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(row.title + (row.subtitle.map { ", " + $0 } ?? ""))
        .accessibilityAddTraits(row.run == nil ? [] : .isButton)
        .accessibilityIdentifier(row.id)
        .accessibilityAction(.default) { row.run?() }
    }

    @ViewBuilder private var icon: some View {
        switch row.icon {
        case .symbol(let name, let color):
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(color.opacity(0.16))
                .overlay(Image(systemName: name).font(.system(size: 16, weight: .medium)).foregroundStyle(color))
        case .tab(let tab):
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.07))
                .overlay(TabIconView(tab: tab, size: 20))
        case .page(let url, let favicon, let title, let custom, let customColor):
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.07))
                .overlay(TabIconView(customIcon: custom, customIconColor: customColor, faviconURL: favicon, pageURL: url, size: 20, fallbackText: title))
        case .space(let space):
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(space.color.opacity(0.18))
                .overlay(SpaceIconView(icon: space.icon, color: space.color, size: 16))
        }
    }
}
