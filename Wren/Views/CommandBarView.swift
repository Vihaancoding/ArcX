import SwiftUI
import AppKit

/// Spotlight-style command bar (⌘T, ⌘L, ⌘K, ⌘⇧P). One field for URLs, search, open tabs,
/// spaces, bookmarks, history and browser commands, fully keyboard-driven.
/// Results come only from in-memory data — no preview web views are created.
struct CommandBarView: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow
    let opensNewTab: Bool
    let scope: CommandBarScope

    @State private var text: String
    @State private var highlighted = 0
    @FocusState private var focused: Bool
    /// When the arrow keys last moved the highlight. Rows scrolling under a resting pointer must
    /// not steal it back, which made the highlight jump while arrowing through a long list.
    @State private var lastKeyNavigation = Date.distantPast
    /// Where the pointer was when the bar opened. Opening the bar under a resting pointer must
    /// not highlight the row beneath it (Enter would then run the wrong result); hover only
    /// counts once the pointer has actually moved.
    @State private var pointerOrigin = NSEvent.mouseLocation
    @State private var pointerMoved = false

    init(initialText: String, opensNewTab: Bool, scope: CommandBarScope) {
        self.opensNewTab = opensNewTab
        self.scope = scope
        _text = State(initialValue: initialText)
    }

    var body: some View {
        let groups = buildGroups()
        let flat = groups.flatMap { $0.items }

        ZStack(alignment: .top) {
            Color.black.opacity(0.08)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { state.hideCommandBar() }

            VStack(spacing: 0) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: scope == .spaces ? "square.stack" : (scope == .tabs ? "rectangle.stack" : "magnifyingglass"))
                        .font(.system(size: DS.Icon.toolbar + 3, weight: .regular))
                        .foregroundStyle(DS.Palette.textTertiary)
                    TextField(placeholder, text: $text)
                        .textFieldStyle(.plain)
                        .font(DS.Font.input)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .focused($focused)
                        .onSubmit { activate(flat, at: highlighted) }
                        .onExitCommand { state.hideCommandBar() }
                        .onKeyPress(.downArrow) {
                            move(1, count: flat.count)
                            return .handled
                        }
                        .onKeyPress(.upArrow) {
                            move(-1, count: flat.count)
                            return .handled
                        }
                        .accessibilityIdentifier("command-bar-field")
                    if !text.isEmpty {
                        Button {
                            text = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: DS.Icon.toolbar + 1))
                                .foregroundStyle(DS.Palette.textTertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, DS.Spacing.lg)
                .frame(height: 56)

                if !flat.isEmpty {
                    Rectangle()
                        .fill(DS.Palette.hairline)
                        .frame(height: 0.5)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(groups) { group in
                                    SectionHeader(title: group.section.rawValue)
                                        .padding(.horizontal, DS.Spacing.sm)
                                        .padding(.top, DS.Spacing.sm)
                                        .padding(.bottom, DS.Spacing.xxs)
                                    ForEach(group.items) { item in
                                        let index = flat.firstIndex { $0.id == item.id } ?? 0
                                        CommandRow(item: item, highlighted: index == highlighted)
                                            .id(item.id)
                                            .onTapGesture { activate(flat, at: index) }
                                            .onHover { inside in
                                                guard inside, Date().timeIntervalSince(lastKeyNavigation) > 0.25 else { return }
                                                if !pointerMoved {
                                                    let now = NSEvent.mouseLocation
                                                    pointerMoved = abs(now.x - pointerOrigin.x) + abs(now.y - pointerOrigin.y) > 3
                                                }
                                                if pointerMoved { highlighted = index }
                                            }
                                    }
                                }
                            }
                            .padding(.horizontal, DS.Spacing.xs)
                            .padding(.bottom, DS.Spacing.xs)
                        }
                        .frame(maxHeight: 400)
                        .fixedSize(horizontal: false, vertical: true)
                        .onChange(of: highlighted) {
                            if flat.indices.contains(highlighted) {
                                proxy.scrollTo(flat[highlighted].id)
                            }
                        }
                    }
                } else if scope == .spaces || scope == .tabs {
                    Rectangle()
                        .fill(DS.Palette.hairline)
                        .frame(height: 0.5)
                    Text(scope == .tabs ? "No matching tabs" : "No matching spaces")
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                }
            }
            // Narrower windows shrink the bar instead of clipping it.
            .frame(maxWidth: 640)
            .floatingSurface()
            .padding(.horizontal, DS.Spacing.xl)
            .padding(.top, 96)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Command bar")
            .accessibilityIdentifier("command-bar")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { focused = true }
        .onChange(of: text) { highlighted = 0 }
    }

    private var placeholder: String {
        switch scope {
        case .spaces: return "Switch to space…"
        case .tabs: return "Search open tabs in every Space…"
        case .all: return opensNewTab ? "Search \(SearchEngine.current.name), enter website, or + to capture" : "Go to website, search or run a command"
        }
    }

    private func move(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        lastKeyNavigation = Date()
        highlighted = (highlighted + delta + count) % count
    }

    private func activate(_ items: [CommandItem], at index: Int) {
        guard !items.isEmpty else {
            state.hideCommandBar()
            return
        }
        let item = items[min(max(index, 0), items.count - 1)]
        state.hideCommandBar()
        switch item.kind {
        case .open(let url):
            state.open(url, inNewTab: opensNewTab)
        case .switchTab(let tab):
            withAnimation(DS.Motion.quick) { state.select(tab) }
        case .switchSpace(let space):
            state.selectSpace(space)
        case .run(let action):
            action()
        }
    }

    // MARK: Results

    private func buildGroups() -> [CommandResultGroup] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = query.lowercased()

        if scope == .spaces {
            return [CommandResultGroup(section: .spaces, items: spaceItems(matching: needle, includeCurrent: true))]
                .filter { !$0.items.isEmpty }
        }

        if scope == .tabs {
            let hits = TabTools.search(query, in: state.spaces, profileID: state.currentProfileID, limit: 50)
            return [CommandResultGroup(section: .tabs, items: hits.map { tabItem($0.tab) })].filter { !$0.items.isEmpty }
        }

        // "+ buy milk" captures instead of searching: the kind is one Return away.
        if query.hasPrefix("+") {
            let body = String(query.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            let kinds: [CaptureItem.Kind] = [.priority, .task, .note, .link]
            return [CommandResultGroup(section: .capture, items: kinds.map { kind in
                let title: String
                switch kind {
                case .priority: title = body.isEmpty ? "Capture a priority…" : "Priority: \(body)"
                case .task: title = body.isEmpty ? "Capture a task…" : "Task: \(body)"
                case .note: title = body.isEmpty ? "Capture a note…" : "Note: \(body)"
                case .link: title = body.isEmpty ? "Save the current page to read later" : "Read later: \(body)"
                }
                return CommandItem(id: "capture:\(kind.rawValue)", section: .capture, title: title,
                                   subtitle: kind == .link ? "Reading Queue" : "Quick Capture", icon: kind.symbol,
                                   kind: .run {
                    if kind == .link, body.isEmpty { state.saveCurrentPageToReadingQueue() } else { state.quickCapture(kind, text: body) }
                })
            })]
        }

        var groups: [CommandResultGroup] = []
        var seenURLs = Set<String>()

        if query.isEmpty {
            // Private tabs are not offered as "recent"; typing finds them, labelled Private.
            let recent = (state.currentSpace?.allTabs ?? [])
                .filter { $0 !== state.selectedTab && !$0.isPrivate }
                .sorted { $0.lastActive > $1.lastActive }
                .prefix(5)
            groups.append(CommandResultGroup(section: .tabs, items: recent.map(tabItem)))
            groups.append(CommandResultGroup(section: .spaces, items: spaceItems(matching: "", includeCurrent: false)))
            groups.append(CommandResultGroup(section: .commands, items: Array(commandItems(matching: "").prefix(5))))
            return groups.filter { !$0.items.isEmpty }
        }

        func matches(_ title: String, _ url: URL?) -> Bool {
            title.lowercased().contains(needle) || (url?.absoluteString.lowercased().contains(needle) ?? false)
        }

        // The page you typed, when it is one: Enter should open it.
        var goItems: [CommandItem] = []
        if let url = URLParser.url(from: query) {
            goItems.append(CommandItem(id: "go:\(url.absoluteString)", section: .suggestions, title: url.absoluteString,
                                       subtitle: "Open website", icon: "arrow.up.right", kind: .open(url)))
            seenURLs.insert(url.absoluteString)
        }
        let webItem = CommandItem(id: "search:\(query)", section: .web, title: query,
                                  subtitle: "Search \(SearchEngine.current.name)", icon: "magnifyingglass",
                                  kind: .open(URLParser.searchURL(for: query)))

        // Open tabs, all spaces.
        let tabs = TabTools.search(query, in: state.spaces, profileID: state.currentProfileID, limit: 6).map(\.tab)
        tabs.forEach { if let url = $0.url { seenURLs.insert(url.absoluteString) } }

        // This space's favorites, which open in the current tab like a click on them.
        var favoriteItems: [CommandItem] = []
        for favorite in state.favorites where favoriteItems.count < 4 && matches(favorite.title, favorite.url) {
            guard seenURLs.insert(favorite.url.absoluteString).inserted else { continue }
            favoriteItems.append(CommandItem(id: "fav:\(favorite.id)", section: .favorites, title: favorite.title,
                                             subtitle: favorite.url.host() ?? favorite.url.absoluteString,
                                             pageURL: favorite.url, customIcon: favorite.customIcon,
                                             customIconColor: favorite.customIconColor,
                                             kind: .run { state.openFavorite(favorite) }))
        }

        var bookmarkItems: [CommandItem] = []
        for mark in state.bookmarks where bookmarkItems.count < 3 && matches(mark.title, mark.url) {
            guard seenURLs.insert(mark.url.absoluteString).inserted else { continue }
            bookmarkItems.append(CommandItem(id: "bm:\(mark.id)", section: .bookmarks, title: mark.title,
                                             subtitle: mark.url.host() ?? mark.url.absoluteString, pageURL: mark.url,
                                             kind: .open(mark.url)))
        }

        // History, most recent first.
        var past: [CommandItem] = []
        for entry in state.history.reversed() {
            if past.count >= 5 { break }
            guard matches(entry.title, entry.url), seenURLs.insert(entry.url.absoluteString).inserted else { continue }
            past.append(CommandItem(id: "h:\(entry.id)", section: .history,
                                    title: entry.title.isEmpty ? entry.url.absoluteString : entry.title,
                                    subtitle: entry.url.host() ?? entry.url.absoluteString, pageURL: entry.url,
                                    kind: .open(entry.url)))
        }

        // What Enter does: open a typed address; else jump to a tab or favorite whose name or
        // site starts with what you typed; else search. The search row moves to the end only in
        // the second case, so it never pushes a clear match down the list.
        let strongMatch = tabs.contains { $0.displayTitle.lowercased().hasPrefix(needle) || ($0.url?.host()?.hasPrefix(needle) ?? false) }
            || favoriteItems.contains { $0.title.lowercased().hasPrefix(needle) || ($0.subtitle?.hasPrefix(needle) ?? false) }

        groups.append(CommandResultGroup(section: .suggestions, items: goItems))
        if !strongMatch {
            groups.append(CommandResultGroup(section: .web, items: [webItem]))
        }
        groups.append(CommandResultGroup(section: .tabs, items: tabs.map(tabItem)))
        groups.append(CommandResultGroup(section: .favorites, items: favoriteItems))
        groups.append(CommandResultGroup(section: .spaces, items: spaceItems(matching: needle, includeCurrent: false)))
        groups.append(CommandResultGroup(section: .bookmarks, items: bookmarkItems))
        groups.append(CommandResultGroup(section: .history, items: past))
        groups.append(CommandResultGroup(section: .notes, items: noteItems(matching: query)))
        groups.append(CommandResultGroup(section: .reading, items: readingItems(matching: query)))
        groups.append(CommandResultGroup(section: .captured, items: capturedItems(matching: query)))
        groups.append(CommandResultGroup(section: .commands, items: Array(commandItems(matching: needle).prefix(8))))
        if strongMatch {
            groups.append(CommandResultGroup(section: .web, items: [webItem]))
        }
        return groups.filter { !$0.items.isEmpty }
    }

    private func noteItems(matching query: String) -> [CommandItem] {
        state.workspace.searchNotes(query, profileID: state.currentProfileID, limit: 3).map { note in
            CommandItem(id: "note:\(note.id)", section: .notes, title: note.text.split(separator: "\n").first.map(String.init) ?? note.text,
                        subtitle: note.pageTitle, icon: "note.text", trailing: "Open Page",
                        kind: .run { state.openSaved(note.url) })
        }
    }

    private func readingItems(matching query: String) -> [CommandItem] {
        state.workspace.readingQueue(profileID: state.currentProfileID, query: query)
            .filter { !$0.isCompleted }.prefix(3).map { item in
                CommandItem(id: "read:\(item.id)", section: .reading, title: item.title, subtitle: item.source,
                            pageURL: item.url, trailing: "Open",
                            kind: .run { state.openSaved(item.url) })
            }
    }

    private func capturedItems(matching query: String) -> [CommandItem] {
        state.workspace.captures(profileID: state.currentProfileID, query: query)
            .filter { $0.kind != .link }.prefix(3).map { item in
                CommandItem(id: "cap:\(item.id)", section: .captured, title: item.text, subtitle: item.kind.label,
                            icon: item.kind.symbol, trailing: "Show in Briefing",
                            kind: .run { state.showBriefing() })
            }
    }

    private func tabItem(_ tab: BrowserTab) -> CommandItem {
        let spaceName = state.space(containing: tab)?.name
        let subtitle = [spaceName, tab.isPinned ? "Pinned" : nil, tab.isPrivate ? "Private" : nil]
            .compactMap { $0 }.joined(separator: " · ")
        // Private tabs show a letter tile: no favicon fetch for them.
        return CommandItem(id: "tab:\(tab.id)", section: .tabs, title: tab.displayTitle,
                           subtitle: subtitle.isEmpty ? "Switch to tab" : subtitle,
                           icon: tab.isPrivate ? "eyeglasses" : nil,
                           pageURL: tab.isPrivate ? nil : tab.url, faviconURL: tab.isPrivate ? nil : tab.faviconURL,
                           customIcon: tab.customIcon, customIconColor: tab.customIconColor, trailing: "Switch to Tab",
                           kind: .switchTab(tab))
    }

    private func spaceItems(matching needle: String, includeCurrent: Bool) -> [CommandItem] {
        state.spaces.enumerated().compactMap { index, space in
            guard includeCurrent || space.id != state.currentSpace?.id else { return nil }
            guard needle.isEmpty || space.name.lowercased().contains(needle) || "space".contains(needle) else { return nil }
            return CommandItem(id: "space:\(space.id)", section: .spaces, title: space.name,
                               subtitle: "\(space.allTabs.count) tabs", spaceIcon: space.icon, spaceColor: space.color,
                               shortcut: index < 9 ? "⌃\(index + 1)" : nil,
                               kind: .switchSpace(space))
        }
    }

    private func commandItems(matching needle: String) -> [CommandItem] {
        let tab = state.selectedTab
        var commands: [CommandItem] = []

        func add(_ title: String, _ icon: String, _ shortcut: String?, keywords: String = "", enabled: Bool = true,
                 _ action: @escaping () -> Void) {
            guard enabled else { return }
            if !needle.isEmpty && !(title.lowercased().contains(needle) || keywords.contains(needle)) { return }
            commands.append(CommandItem(id: "cmd:\(title)", section: .commands, title: title, subtitle: nil, icon: icon,
                                        shortcut: shortcut, kind: .run(action)))
        }

        add("Reopen Closed Tab", "arrow.uturn.backward", "⇧⌘T", keywords: "undo restore", enabled: !state.closedTabs.isEmpty) {
            state.reopenClosedTab()
        }
        add("New Private Tab", "eyeglasses", "⇧⌘N", keywords: "incognito private browsing secret") {
            Task { @MainActor in state.newPrivateTab() }
        }
        add("Close All Private Tabs", "eyeglasses", nil, keywords: "incognito private browsing erase",
            enabled: !state.privateTabs.isEmpty) {
            state.closeAllPrivateTabs()
        }
        if state.focus.isActive() {
            add("End Focus", "moon.zzz", nil, keywords: "stop focus mode") { state.endFocus() }
        } else {
            add("Start Focus — 25 minutes", "scope", nil, keywords: "focus mode concentrate distraction") { state.startFocus(minutes: 25) }
            add("Start Focus — 50 minutes", "scope", nil, keywords: "focus mode concentrate distraction") { state.startFocus(minutes: 50) }
            add("Start Focus — until I stop it", "scope", nil, keywords: "focus mode concentrate distraction") { state.startFocus(minutes: nil) }
        }
        add(state.sidebarVisible ? "Hide Sidebar" : "Show Sidebar", "sidebar.left", "⌘S", keywords: "toggle") {
            state.toggleSidebar()
        }
        add(state.splitTabID == nil ? "Open Split View" : "Close Split View", "rectangle.split.2x1", "⌃⇧=",
            keywords: "side by side", enabled: tab != nil) {
            state.toggleSplit()
        }
        if let tab {
            add(tab.isPinned ? "Unpin Tab" : "Pin Tab", tab.isPinned ? "pin.slash" : "pin", "⌘D", keywords: "keep") {
                withAnimation(DS.Motion.standard) { state.togglePin(tab) }
            }
            add("Add to Favorites", "star", nil, keywords: "bookmark") { state.addToFavorites(tab) }
            add("Change Tab Icon…", "face.smiling", nil, keywords: "emoji symbol favicon customize") {
                state.showIconPicker(for: tab)
            }
            add("Rename Tab…", "pencil", nil, keywords: "title name label") { state.beginRename(tab) }
            add("Use Page Title", "arrow.counterclockwise", nil, keywords: "rename reset name",
                enabled: tab.customTitle != nil) {
                state.rename(tab, to: nil)
            }
            add("Copy Link", "link", "⇧⌘C", keywords: "url share") { state.copyCurrentLink() }
            add("Find on Page", "doc.text.magnifyingglass", "⌘F", keywords: "search text") { state.showFindBar() }
            add("Picture in Picture", "pip.enter", "⌥⌘P", keywords: "pip video float player") {
                state.togglePictureInPicture()
            }
            if tab.isPinned {
                add("Back to Pinned URL", "arrow.uturn.backward", "⌥⌘R", keywords: "reset pinned home",
                    enabled: tab.hasLeftPinnedURL) {
                    state.resetPinnedTab(tab)
                }
                add("Set Pinned URL to This Page", "pin.circle", nil, keywords: "pinned home update",
                    enabled: tab.hasLeftPinnedURL) {
                    state.setPinnedURLToCurrentPage(tab)
                }
            }
            add("Zoom In", "plus.magnifyingglass", "⌘=", keywords: "bigger larger text size") { state.zoomIn() }
            add("Zoom Out", "minus.magnifyingglass", "⌘-", keywords: "smaller text size") { state.zoomOut() }
            add("Actual Size", "1.magnifyingglass", "⌘0", keywords: "zoom reset 100") { state.resetZoom() }
            add("Print…", "printer", "⌘P", keywords: "paper") { state.printPage() }
            add("Export as PDF…", "doc.richtext", nil, keywords: "save print pdf") { state.exportPDF() }
            add("Save Page As…", "square.and.arrow.down", "⇧⌘S", keywords: "download web archive offline") {
                state.savePageAs()
            }
            add("Reload Page From Origin", "arrow.clockwise", "⇧⌘R", keywords: "hard refresh cache") {
                state.reloadFromOrigin()
            }
        }
        if state.briefing.enabled {
            add("Morning Briefing", "scope", "⇧⌘B", keywords: "briefing dashboard today hud start day command center") {
                state.showBriefing()
            }
        }
        add("Quick Capture…", "plus.circle", "⌥⌘N", keywords: "capture save note task priority idea inbox +") {
            Task { @MainActor in state.showCommandBar(newTab: true, text: "+ ") }
        }
        add("Capture This Page", "tray.and.arrow.down", nil, keywords: "capture save page link inbox", enabled: tab?.url != nil) {
            state.capturePage()
        }
        add("Save Page to Reading Queue", "book", nil, keywords: "read later reading list queue", enabled: tab?.url != nil) {
            state.saveCurrentPageToReadingQueue()
        }
        add("Add Note to This Page…", "note.text.badge.plus", nil, keywords: "annotate annotation comment memo", enabled: tab?.url != nil) {
            state.beginNote()
        }
        add("Summarise This Page", "list.bullet.rectangle", "⌥⌘S", keywords: "summary summarize tldr key points ollama llama", enabled: tab?.url != nil) {
            state.summarizeCurrentPage()
        }
        add("Copy Citation", "quote.opening", "⌥⌘C", keywords: "cite reference bibliography \(state.citationStyle.label.lowercased())",
            enabled: tab?.url != nil) {
            state.copyCitation()
        }
        for style in CitationStyle.allCases {
            add("Copy Citation as \(style.label)", "quote.opening", nil, keywords: "cite reference bibliography mla apa harvard",
                enabled: tab?.url != nil) {
                state.copyCitation(style: style)
            }
        }
        add("Search Open Tabs…", "rectangle.stack", "⇧⌘A", keywords: "find tab across spaces switch") { state.showTabSearch() }
        add("Close Duplicate Tabs…", "square.on.square.dashed", nil, keywords: "duplicates same tidy dedupe",
            enabled: !state.duplicateTabGroups().isEmpty) {
            state.confirmCloseDuplicates()
        }
        add("Save Space as Session…", "square.stack.3d.up", nil, keywords: "session save tabs group workspace",
            enabled: state.currentSpace != nil) {
            state.sessionNameDraft = state.currentSpace?.name ?? ""
        }
        for session in state.workspace.sessions(profileID: state.currentProfileID).prefix(5) {
            add("Restore Session: \(session.name)", "arrow.uturn.forward.square", nil, keywords: "session restore reopen") {
                state.restoreSession(session)
            }
        }
        if state.briefing.developerMode {
            add("Open Web Inspector", "scope", "⌥⌘I", keywords: "developer devtools inspect element debug", enabled: tab != nil) {
                state.perform(.inspect)
            }
            add("View Page Source", "chevron.left.forwardslash.chevron.right", "⌥⌘U", keywords: "developer html source", enabled: tab != nil) {
                state.perform(.viewSource)
            }
            add("JavaScript Console", "terminal", "⌥⌘J", keywords: "developer console javascript run script", enabled: tab != nil) {
                state.openDevPanel(.console)
            }
            add("Navigation Diagnostics", "waveform.path.ecg", "⌥⌘L", keywords: "developer diagnostics navigation redirects errors log") {
                state.openDevPanel(.diagnostics)
            }
            add("Viewport Tools", "rectangle.dashed", "⌥⌘V", keywords: "developer responsive viewport mobile tablet size resize", enabled: tab != nil) {
                state.openDevPanel(.viewport)
            }
            add("Hard Reload", "arrow.clockwise.circle", nil, keywords: "developer reload cache bypass", enabled: tab != nil) {
                state.perform(.hardReload)
            }
            add("Copy Page Title and URL", "doc.on.doc", nil, keywords: "developer copy markdown link", enabled: tab != nil) {
                state.perform(.copyTitleAndURL)
            }
            add("Clear Data for This Site…", "trash", nil, keywords: "developer clear cookies storage cache site data", enabled: tab?.url?.host() != nil) {
                state.perform(.clearSiteData)
            }
        }
        add("Show Welcome Tour", "hand.wave", nil, keywords: "onboarding tutorial intro guide help getting started") {
            state.showOnboarding()
        }
        add("Add Extension…", "puzzlepiece.extension", nil, keywords: "install chrome safari plugin addon") {
            state.extensions.chooseAndInstall()
        }
        add("Switch Space…", "square.stack", "⇧⌘P", keywords: "workspace") {
            Task { @MainActor in state.showCommandBar(newTab: false, scope: .spaces) }
        }
        add("New Space…", "plus.square.on.square", nil, keywords: "workspace create") { state.spaceSheet = .create }
        if let space = state.currentSpace {
            add("Space Settings…", "gearshape", nil, keywords: "edit rename color icon profile workspace") { state.spaceSheet = .edit(space) }
            add("Clear Today’s Tabs", "xmark.circle", nil, keywords: "close all archive", enabled: !space.tabs.isEmpty) {
                withAnimation(DS.Motion.standard) { state.clearUnpinnedTabs(in: space) }
            }
        }
        add("Show Archive", "archivebox", nil, keywords: "archived closed old tabs restore library") {
            state.historySection = .archived
            openWindow(id: "history")
        }
        add("Show History", "clock", "⌘Y", keywords: "bookmarks") {
            state.historySection = .history
            openWindow(id: "history")
        }
        add("Import from Arc…", "square.and.arrow.down", nil, keywords: "migrate passwords bookmarks") {
            openWindow(id: "arc-import")
        }
        add("Import from Dia…", "square.and.arrow.down", nil, keywords: "migrate passwords bookmarks dia browser company") {
            openWindow(id: "dia-import")
        }
        add("Import from ArcX…", "square.and.arrow.down", nil, keywords: "migrate old wren previous version bookmarks history spaces") {
            openWindow(id: "arcx-import")
        }
        add("Make Wren the Default Browser", "globe", nil, keywords: "default web browser links open set") {
            DefaultBrowser.request { _ in }
        }
        add(state.proxySettings.enabled ? "Turn Proxy Off" : "Turn Proxy On", "network", nil,
            keywords: "proxy socks vpn network ip") {
            state.toggleProxy()
        }
        add("Tab Memory", "memorychip", "⌥⌘M", keywords: "debug sleep performance") { openWindow(id: "memory") }
        add("Passwords…", "key", nil, keywords: "keychain autofill login sign in") {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
        add("Settings…", "gearshape", "⌘,", keywords: "preferences search engine") {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        }
        return commands
    }
}

// MARK: - Model

struct CommandItem: Identifiable {
    enum Section: String {
        case suggestions = "Go to"
        case web = "Search the Web"
        case tabs = "Open Tabs"
        case favorites = "Favorites"
        case spaces = "Spaces"
        case bookmarks = "Bookmarks"
        case history = "History"
        case commands = "Actions"
        case capture = "Quick Capture"
        case notes = "Notes"
        case reading = "Reading Queue"
        case captured = "Captured"
    }

    enum Kind {
        case open(URL)
        case switchTab(BrowserTab)
        case switchSpace(Space)
        case run(() -> Void)
    }

    let id: String
    let section: Section
    let title: String
    var subtitle: String?
    var icon: String?
    var pageURL: URL?
    var faviconURL: URL?
    var customIcon: String?
    var customIconColor: String?
    var spaceIcon: String?
    var spaceColor: Color?
    var shortcut: String?
    var trailing: String?
    let kind: Kind
}

struct CommandResultGroup: Identifiable {
    let section: CommandItem.Section
    let items: [CommandItem]
    var id: String { section.rawValue }
}

private struct CommandRow: View {
    let item: CommandItem
    let highlighted: Bool

    /// One line per result at one height, so rows never change size as categories come and go.
    /// The secondary text (site, space, "Open website") sits beside the title and gives way first.
    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            icon
                .frame(width: 18, height: 18)
            Text(item.title)
                .font(DS.Font.body)
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            if let subtitle = item.subtitle {
                Text(subtitle)
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: DS.Spacing.xs)
            if let shortcut = item.shortcut {
                ShortcutHint(text: shortcut)
            } else if highlighted, let trailing = item.trailing {
                Text(trailing)
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            Image(systemName: "return")
                .font(.system(size: DS.Icon.micro + 1, weight: .semibold))
                .foregroundStyle(DS.Palette.textTertiary)
                .opacity(highlighted ? 1 : 0)
        }
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: 32)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous)
                .fill(highlighted ? DS.Palette.itemSelected : Color.clear)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(highlighted ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var icon: some View {
        if let spaceIcon = item.spaceIcon {
            SpaceIconView(icon: spaceIcon, color: item.spaceColor ?? .accentColor, size: DS.Icon.toolbar)
        } else if item.pageURL != nil {
            TabIconView(customIcon: item.customIcon, customIconColor: item.customIconColor,
                        faviconURL: item.faviconURL, pageURL: item.pageURL, size: DS.Sidebar.favicon,
                        fallbackText: item.title)
        } else {
            Image(systemName: item.icon ?? "circle")
                .font(.system(size: DS.Icon.toolbar, weight: .medium))
                .foregroundStyle(DS.Palette.textSecondary)
        }
    }
}
