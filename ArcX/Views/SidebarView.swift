import SwiftUI
import AppKit

// MARK: - Sidebar

/// The browser's whole interface: nav row, URL pill, favorites, the current space's tabs
/// and the space bar, as one continuous column separated by whitespace and thin dividers.
/// It recedes visually while you read.
struct SidebarView: View {
    @EnvironmentObject private var state: BrowserState
    @AppStorage("quietSidebar") private var quietSidebar = true
    @State private var hovering = false

    private var isQuiet: Bool {
        quietSidebar && !hovering && state.selectedTab != nil && !state.commandBarVisible
    }

    var body: some View {
        VStack(spacing: 0) {
            SidebarToolbar()
            if let space = state.currentSpace {
                AddressField(tab: space.selectedTab)
                    .padding(.horizontal, DS.Sidebar.gap)
                    .padding(.bottom, DS.Sidebar.gap)
            }
            if !state.favorites.isEmpty {
                FavoritesGrid()
                    .padding(.horizontal, DS.Sidebar.gap)
                    .padding(.bottom, DS.Sidebar.gap)
            }
            SpaceSwipeArea(swipe: state.swipe)
            SpaceBar()
        }
        .opacity(isQuiet ? 0.6 : 1)
        .saturation(isQuiet ? 0.4 : 1)
        .animation(hovering ? DS.Motion.quick : .easeInOut(duration: 0.8).delay(1.4), value: isQuiet)
        .onHover { hovering = $0 }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            state.swipe.sidebarFrame = frame
        }
        .onDisappear { state.swipe.sidebarFrame = .zero }
    }
}

/// Hosts the space's tab list, follows the trackpad during a swipe and slides between spaces.
private struct SpaceSwipeArea: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var swipe: SpaceSwipeController

    var body: some View {
        ZStack {
            if let space = state.currentSpace {
                SpaceTabList(space: space)
                    .id(space.id)
                    .transition(.asymmetric(
                        insertion: .move(edge: state.spaceTransitionEdge).combined(with: .opacity),
                        removal: .opacity
                    ))
            }
        }
        .offset(x: swipe.offset)
        .opacity(1 - min(0.35, Double(abs(swipe.offset)) / 300))
        .clipped()
        .animation(DS.Motion.space, value: state.currentSpace?.id)
    }
}

// MARK: - Toolbar

/// Nav row: sidebar toggle, back, forward, reload.
private struct SidebarToolbar: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        HStack(spacing: 2) {
            // Room for the window's traffic lights.
            Color.clear.frame(width: 72, height: 1)
            Spacer(minLength: 0)
            ToolbarIconButton(systemName: "sidebar.left", help: "Hide Sidebar  ⌘S") {
                state.toggleSidebar()
            }
            NavigationButtons(tab: state.selectedTab)
        }
        .padding(.horizontal, DS.Sidebar.gap - 4)
        .frame(height: 40)
        .background(WindowDragArea())
    }
}

/// Transparent area that lets the window be dragged from toolbar regions.
struct WindowDragArea: View {
    var body: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(WindowDragGesture())
    }
}

/// Back, forward and reload for the selected tab; dimmed when there is no tab.
struct NavigationButtons: View {
    let tab: BrowserTab?

    var body: some View {
        if let tab {
            BackForwardButtons(tab: tab)
            ReloadButton(tab: tab)
        } else {
            ToolbarIconButton(systemName: "arrow.left", help: "Back") {}.disabled(true)
            ToolbarIconButton(systemName: "arrow.right", help: "Forward") {}.disabled(true)
            ToolbarIconButton(systemName: "arrow.clockwise", help: "Reload") {}.disabled(true)
        }
    }
}

struct BackForwardButtons: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        ToolbarIconButton(systemName: "arrow.left", help: "Back  ⌘[") { tab.webView?.goBack() }
            .disabled(!tab.canGoBack)
        ToolbarIconButton(systemName: "arrow.right", help: "Forward  ⌘]") { tab.webView?.goForward() }
            .disabled(!tab.canGoForward)
    }
}

private struct ReloadButton: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        ToolbarIconButton(systemName: tab.isLoading ? "xmark" : "arrow.clockwise",
                          help: tab.isLoading ? "Stop  ⌘." : "Reload  ⌘R") {
            if tab.isLoading { tab.webView?.stopLoading() } else { state.reload(tab) }
        }
    }
}

struct ToolbarIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .frame(width: DS.Sidebar.iconButton, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .fill(hovering && isEnabled ? DS.Palette.sidebarHover : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? DS.Palette.textSecondary : DS.Palette.iconDisabled)
        .help(help)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
    }
}

// MARK: - Address field

/// The sidebar URL pill — the browser's only address bar. Shows the current domain; clicking
/// it opens the command bar. Copy-link and site controls sit on the right.
struct AddressField: View {
    @EnvironmentObject private var state: BrowserState
    let tab: BrowserTab?

    var body: some View {
        HStack(spacing: 2) {
            Button {
                state.showCommandBar(newTab: false)
            } label: {
                Group {
                    if let tab {
                        AddressLabel(tab: tab)
                    } else {
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 11, weight: .medium))
                            Text("Search or enter website")
                                .font(DS.Font.sidebarSecondary)
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(DS.Palette.placeholder)
                    }
                }
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Search or enter website  ⌘L")

            if tab?.url != nil {
                PillIconButton(systemName: "link", help: "Copy Link  ⇧⌘C") {
                    state.copyCurrentLink()
                }
            }
            SiteControlsMenu()
        }
        .padding(.leading, DS.Sidebar.rowPadding + 2)
        .padding(.trailing, 4)
        .frame(height: DS.Sidebar.pillHeight)
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.pillRadius, style: .continuous)
                .fill(DS.Palette.sidebarPill)
        )
    }
}

private struct AddressLabel: View {
    @ObservedObject var tab: BrowserTab

    var body: some View {
        HStack(spacing: 6) {
            Text(displayHost)
                .font(DS.Font.address)
                .foregroundStyle(tab.url == nil ? DS.Palette.placeholder : DS.Palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if tab.zoom != 1 {
                Text("\(Int((tab.zoom * 100).rounded()))%")
                    .font(DS.Font.sidebarAction)
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
    }

    private var displayHost: String {
        guard let url = tab.url else { return "Search or enter website" }
        if let host = url.host(), !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return url.absoluteString
    }
}

private struct PillIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .fill(hovering ? DS.Palette.sidebarHover : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(DS.Palette.textSecondary)
        .help(help)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
    }
}

/// Site controls: the page's secondary actions plus History and Settings.
struct SiteControlsMenu: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Menu {
            if let tab = state.selectedTab {
                if let url = tab.url {
                    ShareLink(item: url) { Label("Share…", systemImage: "square.and.arrow.up") }
                }
                Button { state.copyCurrentLink() } label: { Label("Copy Link", systemImage: "link") }
                Divider()
                Button {
                    withAnimation(DS.Motion.standard) { state.togglePin(tab) }
                } label: {
                    Label(tab.isPinned ? "Unpin Tab" : "Pin Tab", systemImage: tab.isPinned ? "pin.slash" : "pin")
                }
                Button { state.addToFavorites(tab) } label: { Label("Add to Favorites", systemImage: "star") }
                Button { state.toggleSplit() } label: {
                    Label(state.splitTabID == nil ? "Open Split View" : "Close Split View", systemImage: "rectangle.split.2x1")
                }
                Divider()
                Button { state.showFindBar() } label: { Label("Find on Page…", systemImage: "magnifyingglass") }
                Menu {
                    Button("Zoom In") { state.zoom(step: 0.1) }
                    Button("Zoom Out") { state.zoom(step: -0.1) }
                    Button("Actual Size") { state.zoom(step: nil) }
                } label: {
                    Label("Zoom", systemImage: "plus.magnifyingglass")
                }
                Divider()
            }
            Button { openWindow(id: "history") } label: { Label("History & Bookmarks", systemImage: "clock") }
            SettingsLink { Label("Settings…", systemImage: "gearshape") }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 11.5, weight: .medium))
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(DS.Palette.textSecondary)
        .help("Site Controls")
    }
}

// MARK: - Favorites

private struct FavoritesGrid: View {
    @EnvironmentObject private var state: BrowserState

    private let columns = Array(repeating: GridItem(.flexible(), spacing: DS.Spacing.xs),
                                count: DS.Sidebar.tileColumns)

    var body: some View {
        LazyVGrid(columns: columns, spacing: DS.Spacing.xs) {
            ForEach(state.favorites) { favorite in
                FavoriteTile(favorite: favorite)
            }
        }
    }
}

private struct FavoriteTile: View {
    @EnvironmentObject private var state: BrowserState
    let favorite: Bookmark
    @State private var hovering = false

    private var isActive: Bool { state.selectedTab?.url == favorite.url }

    /// The open tab for this site, if any; its title drives the notification dot.
    private var openTab: BrowserTab? {
        state.currentSpace?.allTabs.first { $0.url?.host() == favorite.url.host() }
    }

    var body: some View {
        Button {
            withAnimation(DS.Motion.quick) { state.openFavorite(favorite) }
        } label: {
            FaviconView(faviconURL: nil, pageURL: favorite.url, size: DS.Sidebar.tileFavicon, fallbackText: favorite.title)
                .overlay(alignment: .topTrailing) {
                    if let openTab {
                        NotificationDot(tab: openTab)
                            .offset(x: 4, y: -4)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: DS.Sidebar.tileHeight)
                .background(
                    RoundedRectangle(cornerRadius: DS.Sidebar.tileRadius, style: .continuous)
                        .fill(isActive ? DS.Palette.sidebarActive : (hovering ? DS.Palette.sidebarTileHover : DS.Palette.sidebarTile))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(favorite.title)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .contextMenu {
            Button { state.newTab(url: favorite.url) } label: { Label("Open in New Tab", systemImage: "plus.square.on.square") }
            Button { copyToPasteboard(favorite.url.absoluteString) } label: { Label("Copy Link", systemImage: "link") }
            ShareLink(item: favorite.url) { Label("Share…", systemImage: "square.and.arrow.up") }
            Divider()
            Button(role: .destructive) { state.removeFavorite(favorite) } label: {
                Label("Remove from Favorites", systemImage: "star.slash")
            }
        }
    }
}

/// Small red dot shown when a site reports unread items in its title, e.g. "Inbox (3) – Gmail".
private struct NotificationDot: View {
    @ObservedObject var tab: BrowserTab

    private var hasUnread: Bool {
        tab.title.range(of: #"\(\d+\+?\)"#, options: .regularExpression) != nil
    }

    var body: some View {
        if hasUnread {
            Circle()
                .fill(DS.Palette.notification)
                .frame(width: 7, height: 7)
                .allowsHitTesting(false)
        }
    }
}

// MARK: - Tab list

/// Drag payload for tabs: "arcx-tab:<uuid>". Plain URLs dropped from elsewhere open as tabs.
enum TabDrag {
    static let prefix = "arcx-tab:"

    static func payload(for tab: BrowserTab) -> String { prefix + tab.id.uuidString }

    static func tabID(from string: String) -> UUID? {
        guard string.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(string.dropFirst(prefix.count)))
    }

    /// Handles a drop into `space`'s pinned or open tabs before `anchor` (nil = end).
    @MainActor
    static func handle(_ items: [String], state: BrowserState, space: Space, pinned: Bool, before anchor: BrowserTab?) -> Bool {
        guard let item = items.first else { return false }
        if let id = tabID(from: item), let tab = state.tab(withID: id) {
            withAnimation(DS.Motion.standard) {
                state.moveTab(tab, to: space, pinned: pinned, before: anchor)
            }
            return true
        }
        if let url = URLParser.url(from: item), let tab = state.newTab(url: url, in: space, select: false) {
            withAnimation(DS.Motion.standard) {
                state.moveTab(tab, to: space, pinned: pinned, before: anchor)
            }
            return true
        }
        return false
    }
}

private struct SpaceTabList: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    @Namespace private var rows
    @State private var collapsedFolders: Set<String> = []

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: DS.Sidebar.rowSpacing) {
                SpaceHeader(space: space)

                pinnedTabs

                // Pinned and open tabs are one list, split only by this divider.
                SectionDivider { items in
                    TabDrag.handle(items, state: state, space: space, pinned: true, before: nil)
                }

                if !space.tabs.isEmpty {
                    TidyClearRow(space: space)
                }
                NewTabRow()
                ForEach(space.tabs) { tab in
                    row(tab, pinned: false)
                }
                // Dropping below the last tab appends to the open tabs.
                Color.clear
                    .frame(height: 44)
                    .contentShape(Rectangle())
                    .dropDestination(for: String.self) { items, _ in
                        TabDrag.handle(items, state: state, space: space, pinned: false, before: nil)
                    }
            }
            .padding(.horizontal, DS.Sidebar.gap)
            .animation(DS.Motion.standard, value: space.pinnedTabs.map(\.id))
            .animation(DS.Motion.standard, value: space.tabs.map(\.id))
        }
    }

    @ViewBuilder
    private var pinnedTabs: some View {
        if space.pinnedTabs.isEmpty {
            DropHint(text: "Drag tabs here to keep them") { items in
                TabDrag.handle(items, state: state, space: space, pinned: true, before: nil)
            }
        } else {
            ForEach(space.pinnedTabs.filter { $0.folder == nil }) { tab in
                row(tab, pinned: true)
            }
            ForEach(space.pinnedFolders, id: \.self) { folder in
                FolderRow(name: folder, collapsed: collapsedFolders.contains(folder)) {
                    withAnimation(DS.Motion.standard) {
                        if collapsedFolders.contains(folder) {
                            collapsedFolders.remove(folder)
                        } else {
                            collapsedFolders.insert(folder)
                        }
                    }
                }
                if !collapsedFolders.contains(folder) {
                    ForEach(space.pinnedTabs.filter { $0.folder == folder }) { tab in
                        row(tab, pinned: true)
                            .padding(.leading, DS.Spacing.sm)
                    }
                }
            }
        }
    }

    private func row(_ tab: BrowserTab, pinned: Bool) -> some View {
        TabRow(tab: tab, isSelected: space.selectedTabID == tab.id, isSplitPartner: state.splitTabID == tab.id) { items in
            TabDrag.handle(items, state: state, space: space, pinned: pinned, before: tab)
        }
        .matchedGeometryEffect(id: tab.id, in: rows)
        .transition(.asymmetric(
            insertion: .opacity.combined(with: .move(edge: .top)),
            removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .leading))
        ))
    }
}

/// Named space header: chevron and name switch spaces; "⋯" holds the space's actions.
private struct SpaceHeader: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    @AppStorage(BrowserState.archiveHoursKey) private var archiveHours = BrowserState.defaultArchiveHours

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            Menu {
                ForEach(state.spaces) { item in
                    Button {
                        state.selectSpace(item)
                    } label: {
                        if item.id == space.id {
                            Label(item.name, systemImage: "checkmark")
                        } else {
                            Text(item.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .bold))
                    Text(space.name)
                        .font(DS.Font.spaceHeader)
                        .lineLimit(1)
                }
                .foregroundStyle(DS.Palette.textSecondary)
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Switch space  ⌘⇧P · or swipe with two fingers")

            Spacer(minLength: 0)

            Menu {
                Button { state.spaceSheet = .edit(space) } label: { Label("Edit “\(space.name)”…", systemImage: "pencil") }
                Button { state.spaceSheet = .create } label: { Label("New Space…", systemImage: "plus") }
                Divider()
                Picker("Archive Open Tabs After", selection: $archiveHours) {
                    Text("12 Hours").tag(12)
                    Text("24 Hours").tag(24)
                    Text("7 Days").tag(24 * 7)
                    Text("30 Days").tag(24 * 30)
                    Text("Never").tag(0)
                }
                Button("Clear Open Tabs") {
                    withAnimation(DS.Motion.standard) { state.clearUnpinnedTabs(in: space) }
                }
                .disabled(space.tabs.isEmpty)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(DS.Palette.textSecondary)
            .help("Space options")
        }
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: DS.Sidebar.rowHeight - 6)
    }
}

/// Thin divider between pinned and open tabs. Dropping on it pins to the end of the list.
private struct SectionDivider: View {
    let onDrop: ([String]) -> Bool
    @State private var targeted = false

    var body: some View {
        Rectangle()
            .fill(targeted ? Color.accentColor.opacity(0.7) : DS.Palette.sidebarDivider)
            .frame(height: targeted ? 2 : 1)
            .padding(.horizontal, DS.Sidebar.rowPadding)
            .frame(maxWidth: .infinity)
            .frame(height: DS.Sidebar.gap * 2)
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in onDrop(items) } isTargeted: { targeted = $0 }
            .animation(DS.Motion.hover, value: targeted)
    }
}

/// "Tidy" and "Clear", right-aligned under the divider.
private struct TidyClearRow: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    @AppStorage(BrowserState.archiveHoursKey) private var archiveHours = BrowserState.defaultArchiveHours

    var body: some View {
        HStack(spacing: DS.Spacing.sm) {
            Spacer()
            Button {
                withAnimation(DS.Motion.standard) { state.tidyTabs(in: space) }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 10, weight: .medium))
                    Text("Tidy")
                }
            }
            .help("Group open tabs by site")
            Button("Clear") {
                withAnimation(DS.Motion.standard) { state.clearUnpinnedTabs(in: space) }
            }
            .help(archiveHelp)
        }
        .buttonStyle(.plain)
        .font(DS.Font.sidebarAction)
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: 22)
    }

    private var archiveHelp: String {
        guard archiveHours > 0 else { return "Close all open tabs. Pin a tab to keep it." }
        let period = archiveHours % 24 == 0 ? "\(archiveHours / 24) day\(archiveHours == 24 ? "" : "s")" : "\(archiveHours) hours"
        return "Close all open tabs. Unused open tabs are archived after \(period) (History › Archived); pin a tab to keep it."
    }
}

private struct DropHint: View {
    let text: String
    let onDrop: ([String]) -> Bool
    @State private var targeted = false

    var body: some View {
        Text(text)
            .font(DS.Font.sidebarSecondary)
            .foregroundStyle(DS.Palette.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: DS.Sidebar.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                    .strokeBorder(targeted ? Color.accentColor.opacity(0.6) : DS.Palette.sidebarDivider,
                                  style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
            .contentShape(Rectangle())
            .dropDestination(for: String.self) { items, _ in onDrop(items) } isTargeted: { targeted = $0 }
            .animation(DS.Motion.hover, value: targeted)
    }
}

private struct FolderRow: View {
    let name: String
    let collapsed: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: collapsed ? "folder" : "folder.fill")
                .font(.system(size: 12))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: DS.Sidebar.favicon)
            Text(name)
                .font(DS.Font.tabTitle)
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .rotationEffect(.degrees(collapsed ? 0 : 90))
                .foregroundStyle(DS.Palette.textSecondary)
        }
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: DS.Sidebar.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                .fill(hovering ? DS.Palette.sidebarHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: toggle)
        .animation(DS.Motion.hover, value: hovering)
    }
}

private struct NewTabRow: View {
    @EnvironmentObject private var state: BrowserState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: 12, weight: .medium))
                .frame(width: DS.Sidebar.favicon)
            Text("New Tab")
                .font(DS.Font.tabTitle)
            Spacer()
        }
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: DS.Sidebar.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                .fill(hovering ? DS.Palette.sidebarHover : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { state.showCommandBar(newTab: true) }
        .animation(DS.Motion.hover, value: hovering)
    }
}

struct TabRow: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    let isSelected: Bool
    let isSplitPartner: Bool
    let onDrop: ([String]) -> Bool
    @State private var hovering = false
    @State private var dropTargeted = false

    var body: some View {
        HStack(spacing: 10) {
            FaviconView(faviconURL: tab.faviconURL, pageURL: tab.url, size: DS.Sidebar.favicon, fallbackText: tab.displayTitle)
                .opacity(tab.isAsleep && !isSelected ? 0.7 : 1)
                .saturation(tab.isAsleep && !isSelected ? 0.6 : 1)
            Text(tab.displayTitle)
                .font(DS.Font.tabTitle)
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: DS.Spacing.xxs)
            if isSplitPartner {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: 10))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            if hovering {
                Button {
                    withAnimation(DS.Motion.standard) { state.closeTab(tab) }
                } label: {
                    Image(systemName: tab.isPinned ? "minus" : "xmark")
                        .font(.system(size: 8.5, weight: .bold))
                        .frame(width: 20, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(DS.Palette.sidebarHover)
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(DS.Palette.textSecondary)
                .help(tab.isPinned ? "Unload  ⌘W" : "Close  ⌘W")
                .transition(.opacity)
            } else if tab.isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 18, height: 18)
            }
        }
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: DS.Sidebar.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                .fill(isSelected ? DS.Palette.sidebarActive : (hovering ? DS.Palette.sidebarHover : Color.clear))
                .shadow(color: isSelected ? DS.Palette.shadow : .clear, radius: 1.5, y: 0.5)
        )
        .overlay(alignment: .top) {
            if dropTargeted {
                Capsule()
                    .fill(Color.accentColor)
                    .frame(height: 2)
                    .padding(.horizontal, 6)
                    .offset(y: -1)
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture {
            withAnimation(DS.Motion.quick) { state.select(tab) }
        }
        .draggable(TabDrag.payload(for: tab)) {
            HStack(spacing: 8) {
                FaviconView(faviconURL: tab.faviconURL, pageURL: tab.url, size: DS.Sidebar.favicon, fallbackText: tab.displayTitle)
                Text(tab.displayTitle).font(DS.Font.tabTitle).lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(width: 220, height: DS.Sidebar.rowHeight, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous))
        }
        .dropDestination(for: String.self) { items, _ in onDrop(items) } isTargeted: { dropTargeted = $0 }
        .contextMenu { TabContextMenu(tab: tab) }
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.quick, value: isSelected)
        .animation(DS.Motion.hover, value: dropTargeted)
    }
}

/// Compact, native context menu with clear groups.
struct TabContextMenu: View {
    @EnvironmentObject private var state: BrowserState
    let tab: BrowserTab

    var body: some View {
        Button {
            withAnimation(DS.Motion.standard) { state.togglePin(tab) }
        } label: {
            Label(tab.isPinned ? "Unpin Tab" : "Pin Tab", systemImage: tab.isPinned ? "pin.slash" : "pin")
        }
        Button { state.addToFavorites(tab) } label: { Label("Add to Favorites", systemImage: "star") }
        if tab !== state.selectedTab, state.space(containing: tab) === state.currentSpace {
            Button { state.openSplit(with: tab) } label: { Label("Open in Split View", systemImage: "rectangle.split.2x1") }
        }
        Menu {
            ForEach(state.spaces.filter { $0 !== state.space(containing: tab) }) { space in
                Button(space.name) {
                    withAnimation(DS.Motion.standard) { state.move(tab, to: space) }
                }
            }
        } label: {
            Label("Move to Space", systemImage: "arrow.right.square")
        }
        Divider()
        Button {
            if let url = tab.url { copyToPasteboard(url.absoluteString) }
        } label: {
            Label("Copy Link", systemImage: "link")
        }
        if let url = tab.url {
            ShareLink(item: url) { Label("Share…", systemImage: "square.and.arrow.up") }
        }
        Button { state.duplicate(tab) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        if !tab.isAsleep && !state.isVisible(tab) {
            Button {
                Task { await state.sleepTab(tab) }
            } label: {
                Label("Put to Sleep", systemImage: "moon.zzz")
            }
        }
        Divider()
        Button(role: .destructive) {
            withAnimation(DS.Motion.standard) { state.closeTab(tab) }
        } label: {
            Label(tab.isPinned ? "Unload Tab" : "Close Tab", systemImage: "xmark")
        }
    }
}

func copyToPasteboard(_ string: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
}
