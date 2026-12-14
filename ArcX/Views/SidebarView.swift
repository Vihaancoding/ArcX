import SwiftUI
import AppKit

// MARK: - Sidebar

/// The browser's whole interface: nav row, URL pill, favorites, the current space's tabs
/// and the space bar, as one continuous column separated by whitespace and thin dividers.
/// It recedes through hierarchy (quiet inactive rows, one strong selection), never by
/// fading the whole column.
struct SidebarView: View {
    @EnvironmentObject private var state: BrowserState
    @State private var height: CGFloat = 700
    /// Identifies this sidebar's report of its frame to the swipe controller.
    @State private var frameOwner = UUID()

    var body: some View {
        VStack(spacing: 0) {
            SidebarToolbar()
            if let space = state.currentSpace {
                AddressField(tab: space.selectedTab)
                    .padding(.horizontal, DS.Sidebar.gap)
                    .padding(.bottom, DS.Sidebar.gap)
                StatusPills(tab: space.selectedTab)
            }
            SpaceSwipeArea(swipe: state.swipe, favoritesLimit: DS.Sidebar.favoritesLimit(forSidebarHeight: height))
            SpaceBar()
        }
        .overlay(alignment: .bottomTrailing) {
            if UITestSupport.isActive {
                Text(state.uiTestDropLog.joined(separator: " | "))
                    .font(.system(size: 1))
                    .frame(width: 1, height: 1)
                    .opacity(0.02)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("drop-log")
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            state.swipe.reportSidebarFrame(frame, owner: frameOwner)
            height = frame.height
        }
        // The docked and overlay sidebars can overlap while one replaces the other: only clear the
        // frame if it is still the one this sidebar reported.
        .onDisappear { state.swipe.clearSidebarFrame(owner: frameOwner) }
    }
}

/// Hosts a page per space (its favorites above its tab list), follows the trackpad during a
/// swipe and slides between spaces. Favorites belong to the space, so they are part of the page:
/// they slide with it, and no sibling above the page has to change height when the space does.
/// While swiping, the neighbor's page sits beside the current one, so the fingers drag both;
/// when the swipe commits, the neighbor's page simply becomes the current one.
private struct SpaceSwipeArea: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var swipe: SpaceSwipeController
    let favoritesLimit: CGFloat
    /// Where the arriving page starts when a space is chosen (not swiped to), easing to 0.
    @State private var entryOffset: CGFloat = 0
    @State private var entryOpacity: Double = 1

    var body: some View {
        let width = swipe.pageWidth
        ZStack {
            ForEach(pages) { page in
                SpacePageView(space: page.space, favoritesLimit: favoritesLimit)
                    .offset(x: CGFloat(page.position) * width + (page.position == 0 ? entryOffset : 0))
                    .opacity(page.position == 0 ? entryOpacity : 1)
                    .allowsHitTesting(page.position == 0)
                    .accessibilityHidden(page.position != 0)
            }
        }
        .offset(x: swipe.offset)
        .clipped()
        .onChange(of: state.currentSpace?.id) { _, _ in beginEntry() }
    }

    /// Slides the new space's page in from the side it lies on. The page is placed at its start
    /// in one update and eased to rest in the next, so it never shows at rest for a frame first.
    private func beginEntry() {
        guard state.animatesSpaceChange, !DS.Motion.reducesMotion else {
            entryOffset = 0
            entryOpacity = 1
            return
        }
        let direction: CGFloat = state.spaceTransitionEdge == .trailing ? 1 : -1
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            entryOffset = direction * 32
            entryOpacity = 0
        }
        DispatchQueue.main.async {
            withAnimation(DS.Motion.space) {
                entryOffset = 0
                entryOpacity = 1
            }
        }
    }

    /// The current space at position 0, plus the neighbor being swiped toward at ±1.
    private var pages: [SpacePage] {
        guard let current = state.currentSpace else { return [] }
        var pages = [SpacePage(space: current, position: 0)]
        if let target = swipe.target {
            pages.append(SpacePage(space: target.space, position: target.direction))
        }
        return pages
    }
}

/// One space's tab list in the swipe area, keyed by space so a page keeps its view (and scroll
/// position) when it goes from neighbor to current.
private struct SpacePage: Identifiable {
    let space: Space
    /// 0 = current, -1 = previous (left), +1 = next (right).
    let position: Int
    var id: UUID { space.id }
}

/// One space's page: favorites, then the tab list. Keyed by space, so the page keeps its views
/// (and the list its scroll position) when it goes from neighbor to current.
private struct SpacePageView: View {
    @ObservedObject var space: Space
    let favoritesLimit: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            FavoritesSection(space: space, maxHeight: favoritesLimit)
            SpaceTabList(space: space)
        }
    }
}

// MARK: - Toolbar

/// Nav row: sidebar toggle beside the traffic lights, back / forward / reload on the right. Also
/// the only toolbar while the sidebar auto-hides: it comes along when the sidebar slides out.
private struct SidebarToolbar: View {
    @EnvironmentObject private var state: BrowserState
    /// True in the docked sidebar, false in the overlay that slides out from the left edge.
    @Environment(\.anchorsIconPicker) private var isDocked

    var body: some View {
        HStack(spacing: 2) {
            TrafficLightSpacer()
            if isDocked {
                ToolbarIconButton(systemName: "sidebar.left", help: "Hide Sidebar  ⌘S") {
                    state.toggleSidebar()
                }
            } else if !state.sidebarVisible {
                // Peeking from auto-hide: dock it again. (A window too narrow to dock has no toggle.)
                ToolbarIconButton(systemName: "sidebar.left", help: "Keep Sidebar Open  ⌘S") {
                    state.toggleSidebar()
                }
            }
            Spacer(minLength: 0)
            NavigationButtons(tab: state.selectedTab)
            ExtensionsButton(extensions: state.extensions)
        }
        .padding(.horizontal, DS.Sidebar.gap - 4)
        .frame(height: 40)
        .background(WindowDragArea())
    }
}

/// Reserves room for the window's traffic lights, and gives it back in full screen, where
/// they hide and the gap would otherwise look like a layout bug.
struct TrafficLightSpacer: View {
    @State private var fullScreen = false

    var body: some View {
        Color.clear
            .frame(width: fullScreen ? 0 : 72, height: 1)
            .onAppear { fullScreen = NSApp.keyWindow?.styleMask.contains(.fullScreen) ?? false }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { _ in
                fullScreen = true
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.willExitFullScreenNotification)) { _ in
                fullScreen = false
            }
            .animation(DS.Motion.standard, value: fullScreen)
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
                .font(.system(size: DS.Icon.toolbar, weight: .medium))
                .frame(width: DS.Sidebar.iconButton, height: DS.Sidebar.iconButton)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .fill(hovering && isEnabled ? DS.Palette.sidebarHover : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? DS.Palette.textSecondary : DS.Palette.iconDisabled)
        .help(help)
        // "Reload  ⌘R" names the control "Reload"; the shortcut stays in the tooltip.
        .accessibilityLabel(help.components(separatedBy: "  ").first ?? help)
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
                                .font(.system(size: DS.Icon.inline, weight: .medium))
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

            if let tab, tab.isPrivate {
                PrivateBadge()
            }
            if let tab {
                ZoomBadge(tab: tab)
            }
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
        .overlay {
            // The load grows inside the pill, clipped to its shape.
            if let tab {
                LoadProgressFill(tab: tab)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Sidebar.pillRadius, style: .continuous))
            }
        }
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

/// "Private" in the address pill while a private tab is selected.
private struct PrivateBadge: View {
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "eyeglasses")
                .font(.system(size: DS.Icon.micro + 1, weight: .semibold))
            Text("Private")
                .font(DS.Font.secondary.weight(.medium))
        }
        .foregroundStyle(DS.Palette.privateTint)
        .padding(.horizontal, 6)
        .frame(height: 20)
        .background(Capsule().fill(DS.Palette.privateWash))
        .fixedSize()
        .help("Private tab: history, cookies and website data from it are not kept")
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("private-badge")
    }
}

/// "125%" in the address field when the page isn't at actual size. Click for the zoom controls.
private struct ZoomBadge: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        if abs(tab.zoom - 1) > 0.001 {
            Button {
                state.showZoomHUD()
            } label: {
                Text("\(Int((tab.zoom * 100).rounded()))%")
                    .font(DS.Font.secondary)
                    .monospacedDigit()
                    .foregroundStyle(DS.Palette.textTertiary)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Zoom  ⌘= / ⌘- · ⌘0 for actual size")
        }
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
                .font(.system(size: DS.Icon.inline, weight: .medium))
                .frame(width: DS.Sidebar.pillButton, height: DS.Sidebar.pillButton)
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
                Button { state.beginRename(tab) } label: { Label("Rename Tab…", systemImage: "pencil") }
                Button { state.showIconPicker(for: tab) } label: { Label("Change Icon…", systemImage: "face.smiling") }
                Button { state.toggleSplit() } label: {
                    Label(state.splitTabID == nil ? "Open Split View" : "Close Split View", systemImage: "rectangle.split.2x1")
                }
                Divider()
                if tab.isPinned {
                    Button { state.resetPinnedTab(tab) } label: {
                        Label("Back to Pinned URL", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(!tab.hasLeftPinnedURL)
                }
                Divider()
                Button { state.showFindBar() } label: { Label("Find on Page…", systemImage: "magnifyingglass") }
                Menu {
                    Button("Zoom In") { state.zoomIn() }
                    Button("Zoom Out") { state.zoomOut() }
                    Button("Actual Size") { state.resetZoom() }
                } label: {
                    Label("Zoom (\(Int((tab.zoom * 100).rounded()))%)", systemImage: "plus.magnifyingglass")
                }
                Button { state.printPage() } label: { Label("Print…", systemImage: "printer") }
                Button { state.exportPDF() } label: { Label("Export as PDF…", systemImage: "doc.richtext") }
                Button { state.savePageAs() } label: { Label("Save Page As…", systemImage: "square.and.arrow.down") }
                Divider()
            }
            if !state.extensions.installed.isEmpty {
                Menu {
                    ForEach(state.extensions.toolbarItems(for: state.selectedTab)) { item in
                        Button(item.badge.isEmpty ? item.name : "\(item.name)  ·  \(item.badge)") {
                            state.extensions.performAction(item.id, tab: state.selectedTab)
                        }
                        .disabled(!item.isEnabled)
                    }
                } label: {
                    Label("Extensions", systemImage: "puzzlepiece.extension")
                }
            }
            Menu {
                if state.focus.isActive() {
                    Button("End Focus") { state.endFocus() }
                } else {
                    Button("Focus for 25 Minutes") { state.startFocus(minutes: 25) }
                    Button("Focus for 50 Minutes") { state.startFocus(minutes: 50) }
                    Button("Focus Until I Stop It") { state.startFocus(minutes: nil) }
                }
                Divider()
                SettingsLink { Text("Focus Settings…") }
            } label: {
                Label(state.focus.isActive() ? "Focus (on)" : "Focus", systemImage: "scope")
            }
            Button { state.showingSitePermissions = true } label: {
                Label("Site Permissions…", systemImage: "hand.raised")
            }
            .disabled(state.siteOrigin(of: state.selectedTab) == nil)
            Divider()
            if state.briefing.enabled {
                Button { state.showBriefing() } label: { Label("Morning Briefing", systemImage: "scope") }
            }
            Button { state.saveCurrentPageToReadingQueue() } label: { Label("Save to Reading Queue", systemImage: "book") }
                .disabled(state.selectedTab?.url == nil)
            Button { state.beginNote() } label: { Label("Add Note to This Page…", systemImage: "note.text.badge.plus") }
                .disabled(PageIdentity.key(state.selectedTab?.url) == nil)
            Button { state.summarizeCurrentPage() } label: { Label("Summarise This Page", systemImage: "list.bullet.rectangle") }
                .disabled(state.selectedTab?.url == nil)
            Button { state.copyCitation() } label: { Label("Copy Citation", systemImage: "quote.opening") }
                .disabled(state.selectedTab?.url == nil)
            if state.briefing.developerMode {
                Menu {
                    ForEach(DevAction.allCases, id: \.rawValue) { action in
                        Button { state.perform(action) } label: { Label(action.title, systemImage: action.symbol) }
                            .disabled(state.selectedTab?.url == nil && action != .diagnostics)
                    }
                    Divider()
                    Button("JavaScript Console") { state.openDevPanel(.console) }
                    Button("Viewport Tools") { state.openDevPanel(.viewport) }
                } label: {
                    Label("Developer", systemImage: "hammer")
                }
            }
            Divider()
            Button {
                state.historySection = .history
                openWindow(id: "history")
            } label: { Label("History & Bookmarks", systemImage: "clock") }
            Button {
                state.historySection = .archived
                openWindow(id: "history")
            } label: { Label("Archived Tabs", systemImage: "archivebox") }
            SettingsLink { Label("Settings…", systemImage: "gearshape") }
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: DS.Icon.inline, weight: .medium))
                .frame(width: DS.Sidebar.pillButton, height: DS.Sidebar.pillButton)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(DS.Palette.textSecondary)
        .help("Site Controls")
        .accessibilityLabel("Site Controls")
        .popover(isPresented: $state.showingSitePermissions, arrowEdge: .bottom) {
            if let tab = state.selectedTab { SitePermissionsView(tab: tab) }
        }
        .holdsSidebarOpen("site-permissions", while: state.showingSitePermissions)
        // The popover belongs to this sidebar; if the sidebar goes away (hidden, or the overlay
        // closed) the request goes with it instead of reopening the popover later.
        .onDisappear { state.showingSitePermissions = false }
    }
}

// MARK: - Favorites

/// The current space's favorites grid under the address field. Each space has its own
/// favorites, like its pinned tabs. While a tab is being dragged it becomes a drop zone: the
/// grid gets a dashed outline, or — with no favorites yet — a dashed placeholder appears so
/// there is always somewhere to drop.
private struct FavoritesSection: View {
    @EnvironmentObject private var state: BrowserState
    /// Favorites belong to the space, so this view watches the space itself: switching spaces
    /// swaps the list, and adding or removing a favorite redraws it.
    @ObservedObject var space: Space
    let maxHeight: CGFloat

    var body: some View {
        // A private tab can't become a favorite, so dragging one shows no drop zone or outline.
        let draggingTab = state.draggingTabID != nil && !state.draggingPrivateTab
        VStack(spacing: 0) {
            if !space.favorites.isEmpty {
                FavoritesGrid(space: space, maxHeight: maxHeight, showsDropOutline: draggingTab)
                    .padding(.horizontal, DS.Sidebar.gap)
                    .padding(.bottom, DS.Sidebar.gap)
            } else if draggingTab {
                FavoritesDropZone(space: space)
                    .padding(.horizontal, DS.Sidebar.gap)
                    .padding(.bottom, DS.Sidebar.gap)
                    .transition(.opacity)
            }
        }
        .animation(DS.Motion.standard, value: draggingTab)
        .animation(DS.Motion.standard, value: space.favorites.map(\.id))
    }
}

private struct FavoritesGrid: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    let maxHeight: CGFloat
    let showsDropOutline: Bool
    @State private var targeted = false

    /// Tiles have a fixed height, so the grid's height is known without measuring it.
    private var gridHeight: CGFloat {
        let rows = (space.favorites.count + DS.Sidebar.tileColumns - 1) / DS.Sidebar.tileColumns
        return CGFloat(rows) * DS.Sidebar.tileHeight + CGFloat(max(rows - 1, 0)) * DS.Spacing.xs
    }

    /// Two tiles per row; an odd last favorite takes the whole row rather than leaving a hole.
    private var grid: some View {
        let favorites = space.favorites
        let columns = DS.Sidebar.tileColumns
        return VStack(spacing: DS.Spacing.xs) {
            ForEach(Array(stride(from: 0, to: favorites.count, by: columns)), id: \.self) { start in
                HStack(spacing: DS.Spacing.xs) {
                    ForEach(favorites[start..<min(start + columns, favorites.count)]) { favorite in
                        tile(favorite)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func tile(_ favorite: Bookmark) -> some View {
        if let tab = space.selectedTab {
            ActiveFavoriteTile(favorite: favorite, space: space, tab: tab)
        } else {
            FavoriteTile(favorite: favorite, space: space, isActive: false)
        }
    }

    /// The grid sits above the tab list, which is the part of the sidebar that scrolls. Left
    /// unbounded, a long favorites list pushed Pinned, Today and the space bar out of the
    /// window; past the cap it scrolls on its own instead.
    @ViewBuilder
    private var gridContent: some View {
        if gridHeight > maxHeight {
            ScrollView(.vertical, showsIndicators: false) { grid }
                .frame(height: maxHeight)
        } else {
            grid
        }
    }

    var body: some View {
        gridContent
        // Drawn outside the grid's frame so showing it never shifts the tiles.
        .background {
            RoundedRectangle(cornerRadius: DS.Sidebar.tileRadius + 2, style: .continuous)
                .fill(targeted ? Color.accentColor.opacity(0.12) : Color.clear)
                .padding(-DS.Spacing.xxs)
                .allowsHitTesting(false)
        }
        .overlay {
            if showsDropOutline {
                RoundedRectangle(cornerRadius: DS.Sidebar.tileRadius + 2, style: .continuous)
                    .strokeBorder(targeted ? Color.accentColor.opacity(0.6) : DS.Palette.textTertiary.opacity(0.5),
                                  style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                    .padding(-DS.Spacing.xxs)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .contentShape(Rectangle())
        .sidebarDrop("favorites-grid", isTargeted: $targeted, rejectsPrivateTabs: true) { item in
            TabDrag.addToFavorites(item, state: state, space: space, before: nil)
        }
        .animation(DS.Motion.hover, value: targeted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("favorites-grid")
    }
}

/// Shown while dragging a tab when there are no favorites yet.
private struct FavoritesDropZone: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    @State private var targeted = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "star")
                .font(.system(size: DS.Icon.inline, weight: .medium))
            Text("Drop here to add to Favorites")
        }
        .font(DS.Font.sidebarSecondary)
        .foregroundStyle(targeted ? Color.accentColor : DS.Palette.textSecondary)
        .frame(maxWidth: .infinity)
        .frame(height: DS.Sidebar.tileHeight)
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.tileRadius, style: .continuous)
                .fill(targeted ? Color.accentColor.opacity(0.12) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Sidebar.tileRadius, style: .continuous)
                .strokeBorder(targeted ? Color.accentColor.opacity(0.6) : DS.Palette.textTertiary.opacity(0.5),
                              style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
        )
        .contentShape(Rectangle())
        .sidebarDrop("favorites-drop-zone", isTargeted: $targeted, rejectsPrivateTabs: true) { item in
            TabDrag.addToFavorites(item, state: state, space: space, before: nil)
        }
        .animation(DS.Motion.hover, value: targeted)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("favorites-drop-zone")
    }
}

/// Watches the selected tab's URL, so a favorite is outlined exactly while the tab is showing
/// it: navigating away removes the outline and navigating back restores it. Nothing is stored.
private struct ActiveFavoriteTile: View {
    let favorite: Bookmark
    let space: Space
    @ObservedObject var tab: BrowserTab

    var body: some View {
        FavoriteTile(favorite: favorite, space: space, isActive: FavoriteMatch.matches(favorite.url, tab.url))
    }
}

private struct FavoriteTile: View {
    @EnvironmentObject private var state: BrowserState
    let favorite: Bookmark
    let space: Space
    let isActive: Bool
    @State private var hovering = false
    @State private var dropTargeted = false

    /// An open tab for this site in the space, if any; its title drives the notification dot.
    private var openTab: BrowserTab? {
        space.allTabs.first { FavoriteMatch.matches(favorite.url, $0.url) }
            ?? space.allTabs.first { $0.url?.host() == favorite.url.host() }
    }

    var body: some View {
        TabIconView(customIcon: favorite.customIcon, customIconColor: favorite.customIconColor,
                    faviconURL: nil, pageURL: favorite.url, size: DS.Sidebar.tileFavicon,
                    fallbackText: favorite.title, prefersFallbackText: true)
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
            .overlay {
                // The active favorite: a hairline ring, not a glow, on top of the brighter fill.
                RoundedRectangle(cornerRadius: DS.Sidebar.tileRadius, style: .continuous)
                    .strokeBorder(DS.Palette.selectionRing, lineWidth: 1)
                    .opacity(isActive ? 1 : 0)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .leading) {
                // Insertion point: the dropped item lands before this tile.
                if dropTargeted {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: 2)
                        .padding(.vertical, 6)
                        .offset(x: -DS.Spacing.xxs - 1)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .onTapGesture {
                state.openFavorite(favorite)
            }
            .onDrag {
                TabDrag.itemProvider(for: favorite, state: state)
            } preview: {
                DragPreview(title: favorite.title, faviconURL: nil, pageURL: favorite.url,
                            customIcon: favorite.customIcon, customIconColor: favorite.customIconColor)
            }
            .sidebarDrop("favorite-tile", isTargeted: $dropTargeted, rejectsPrivateTabs: true) { item in
                TabDrag.addToFavorites(item, state: state, space: space, before: favorite)
            }
            .help(favorite.title)
            .animation(DS.Motion.hover, value: hovering)
            .animation(DS.Motion.hover, value: dropTargeted)
            .animation(DS.Motion.quick, value: isActive)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(favorite.title)
            .accessibilityValue(isActive ? "Current page" : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { state.openFavorite(favorite) }
            .accessibilityIdentifier("favorite-\(favorite.title)")
            .contextMenu {
                Button { state.openFavoriteInNewTab(favorite) } label: { Label("Open in New Tab", systemImage: "plus.square.on.square") }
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

    /// "(3) X" at the start of the title, or "Inbox (3)" / "Messages (12)" / "Chat (1,204)".
    /// Plain parentheses like "Song (2019)" don't count.
    private var hasUnread: Bool {
        tab.title.range(of: #"^\(\d[\d,.]*\+?\)\s|\b(Inbox|Messages|Chat)\s\(\d[\d,.]*\+?\)"#,
                        options: [.regularExpression, .caseInsensitive]) != nil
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

private struct SpaceTabList: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    @Namespace private var rows
    @State private var collapsedFolders: Set<String> = []
    @State private var pinnedTargeted = false
    @State private var todayTargeted = false
    @State private var listTargeted = false

    var body: some View {
        ScrollViewReader { proxy in
            tabList
                .onChange(of: state.iconPickerTabID) { _, id in
                    revealRow(id, proxy: proxy)
                }
                .onChange(of: state.renamingTabID) { _, id in
                    revealRow(id, proxy: proxy)
                }
                .onAppear {
                    // A long list opens on the current tab instead of the top.
                    if let id = space.selectedTabID { proxy.scrollTo(id) }
                }
        }
    }

    /// Makes sure the row being edited (icon picker or rename) is expanded and on screen.
    private func revealRow(_ id: UUID?, proxy: ScrollViewProxy) {
        guard let id, let tab = space.allTabs.first(where: { $0.id == id }) else { return }
        if let folder = tab.folder, collapsedFolders.contains(folder) {
            collapsedFolders.remove(folder)
        }
        proxy.scrollTo(id)
    }

    private var tabList: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: DS.Sidebar.rowSpacing) {
                SpaceHeader(space: space)
                pinnedSection
                todaySection
                if !space.privateTabs.isEmpty {
                    privateSection
                }
            }
            .padding(.horizontal, DS.Sidebar.gap)
            .animation(DS.Motion.standard, value: space.pinnedTabs.map(\.id))
            .animation(DS.Motion.standard, value: space.tabs.map(\.id))
            .animation(DS.Motion.standard, value: space.privateTabs.map(\.id))
        }
        // Anywhere else in the list (including the empty space below the tabs) appends to the open tabs.
        .sidebarDrop("tab-list", isTargeted: $listTargeted) { item in
            TabDrag.place(item, state: state, space: space, pinned: false, before: nil)
        }
    }

    // Pinned: the whole section (down to and including the divider) is a drop target that
    // appends; rows insert before themselves. Pinned and open tabs read as one list.

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: DS.Sidebar.rowSpacing) {
            if space.pinnedTabs.isEmpty {
                DropHint(text: "Drag tabs here to keep them", targeted: pinnedTargeted,
                         dragging: state.draggingTabID != nil)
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
                    } onDrop: { item in
                        // Dropping on a folder files the tab at the top of that folder.
                        let first = space.pinnedTabs.first { $0.folder == folder }
                        TabDrag.place(item, state: state, space: space, pinned: true, before: first)
                    }
                    if !collapsedFolders.contains(folder) {
                        ForEach(space.pinnedTabs.filter { $0.folder == folder }) { tab in
                            row(tab, pinned: true)
                                .padding(.leading, DS.Spacing.sm)
                        }
                    }
                }
            }
            SectionDivider(targeted: pinnedTargeted)
        }
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                .fill(pinnedTargeted && !space.pinnedTabs.isEmpty ? Color.accentColor.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .sidebarDrop("pinned", isTargeted: $pinnedTargeted) { item in
            TabDrag.place(item, state: state, space: space, pinned: true, before: nil)
        }
        .animation(DS.Motion.hover, value: pinnedTargeted)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pinned-drop-zone")
    }

    // Open tabs: the whole section appends; rows insert before themselves.

    private var todaySection: some View {
        VStack(alignment: .leading, spacing: DS.Sidebar.rowSpacing) {
            if !space.tabs.isEmpty {
                TidyClearRow(space: space)
            }
            NewTabRow()
            ForEach(space.tabs) { tab in
                row(tab, pinned: false)
            }
            // Room to drop below the last tab.
            Color.clear
                .frame(height: 44)
        }
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                .fill(todayTargeted || listTargeted ? Color.accentColor.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .animation(DS.Motion.hover, value: todayTargeted || listTargeted)
        .sidebarDrop("today", isTargeted: $todayTargeted) { item in
            TabDrag.place(item, state: state, space: space, pinned: false, before: nil)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-drop-zone")
    }

    // Private: its own group at the bottom, tinted, never a drop target (private tabs can't be
    // pinned, moved or mixed with saved tabs).

    private var privateSection: some View {
        VStack(alignment: .leading, spacing: DS.Sidebar.rowSpacing) {
            PrivateGroupHeader()
            ForEach(space.privateTabs) { tab in
                TabRow(tab: tab, isSelected: space.selectedTabID == tab.id, isSplitPartner: state.splitTabID == tab.id) { _ in }
                    .id(tab.id)
                    .transition(.opacity)
            }
        }
        .padding(DS.Spacing.xxs)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                .fill(DS.Palette.privateWash)
        )
        .padding(.bottom, DS.Spacing.md)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("private-tabs")
    }

    private func row(_ tab: BrowserTab, pinned: Bool) -> some View {
        TabRow(tab: tab, isSelected: space.selectedTabID == tab.id, isSplitPartner: state.splitTabID == tab.id) { item in
            TabDrag.place(item, state: state, space: space, pinned: pinned, before: tab)
        }
        .id(tab.id)
        .matchedGeometryEffect(id: tab.id, in: rows)
        // Rows fade; the rows around them slide to close or open the gap (layout, not a second
        // effect on the row itself).
        .transition(.opacity)
    }
}

/// "Private" and Close All, above the private tabs.
private struct PrivateGroupHeader: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "eyeglasses")
                .font(.system(size: DS.Icon.inline, weight: .medium))
                .foregroundStyle(DS.Palette.privateTint)
                .frame(width: DS.Sidebar.favicon)
            Text("Private")
                .font(DS.Font.spaceHeader)
                .foregroundStyle(DS.Palette.textPrimary)
            Spacer(minLength: DS.Spacing.xxs)
            SidebarTextButton(title: "Close All",
                              help: "Close every private tab and erase their cookies and website data") {
                withAnimation(DS.Motion.standard) { state.closeAllPrivateTabs() }
            }
        }
        .padding(.leading, DS.Sidebar.rowPadding)
        .padding(.trailing, DS.Spacing.xxs)
        .frame(height: DS.Sidebar.rowHeight - 6)
        .accessibilityElement(children: .contain)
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
                // The name is the list's title, so it takes the primary color. It truncates
                // rather than pushing the options button out of a narrow sidebar.
                // (A Menu label lays out its image first, so the chevron leads the name.)
                HStack(spacing: 5) {
                    Image(systemName: "chevron.down")
                        .font(.system(size: DS.Icon.micro, weight: .semibold))
                        .foregroundStyle(DS.Palette.textTertiary)
                    Text(space.name)
                        .font(DS.Font.spaceHeader)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(maxWidth: .infinity, alignment: .leading)
            .help("Switch space  ⌘⇧P · or swipe with two fingers")

            Menu {
                Button { state.spaceSheet = .edit(space) } label: { Label("“\(space.name)” Settings…", systemImage: "gearshape") }
                Button { state.spaceSheet = .create } label: { Label("New Space…", systemImage: "plus") }
                Text("Profile: \(state.profile(for: space).name)")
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
                    .font(.system(size: DS.Icon.inline, weight: .medium))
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

/// Thin divider between pinned and open tabs. It is part of the pinned drop zone and
/// thickens into an insertion line while that zone is targeted.
private struct SectionDivider: View {
    let targeted: Bool

    var body: some View {
        Rectangle()
            .fill(targeted ? Color.accentColor.opacity(0.7) : DS.Palette.sidebarDivider)
            .frame(height: targeted ? 2 : 1)
            .padding(.horizontal, DS.Sidebar.rowPadding)
            .frame(maxWidth: .infinity)
            .frame(height: DS.Sidebar.gap * 2)
            .animation(DS.Motion.hover, value: targeted)
    }
}

/// "Tidy" and "Clear", right-aligned under the divider.
private struct TidyClearRow: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    @AppStorage(BrowserState.archiveHoursKey) private var archiveHours = BrowserState.defaultArchiveHours

    private let tidyHelp = "Archive duplicate tabs and group the rest by site"

    private func tidy() { withAnimation(DS.Motion.standard) { state.tidyAndReport(in: space) } }
    private func clear() { withAnimation(DS.Motion.standard) { state.clearUnpinnedTabs(in: space) } }

    /// Labels while they fit; then the same two buttons as icons; then one menu. Each step keeps
    /// both actions reachable and named (tooltip, accessibility label), and the row never
    /// squeezes a label to nothing: `ViewThatFits` drops to the next form before that happens.
    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            row
            if let message = state.tidyFeedback {
                Text(message)
                    .font(DS.Font.sidebarSecondary)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .lineLimit(1)
                    .padding(.horizontal, DS.Sidebar.rowPadding)
                    .transition(.opacity)
                    .accessibilityIdentifier("tidy-feedback")
            }
        }
        .animation(DS.Motion.quick, value: state.tidyFeedback)
    }

    private var row: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: DS.Spacing.xxs) {
                Spacer(minLength: 0)
                SidebarTextButton(title: "Tidy", symbol: "wand.and.stars", help: tidyHelp, action: tidy)
                SidebarTextButton(title: "Clear", symbol: "xmark.circle", help: archiveHelp, action: clear)
            }
            HStack(spacing: DS.Spacing.xxs) {
                Spacer(minLength: 0)
                SidebarTextButton(title: "Tidy", symbol: "wand.and.stars", iconOnly: true, help: tidyHelp, action: tidy)
                SidebarTextButton(title: "Clear", symbol: "xmark.circle", iconOnly: true, help: archiveHelp, action: clear)
            }
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Menu {
                    Button("Tidy Tabs", action: tidy)
                    Button("Clear Open Tabs", action: clear)
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: DS.Icon.inline, weight: .medium))
                        .frame(width: 26, height: 24)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Tidy or clear open tabs")
                .accessibilityLabel("Tab actions")
            }
        }
        .padding(.horizontal, DS.Sidebar.rowPadding - DS.Spacing.xs)
        .frame(height: 24)
    }

    private var archiveHelp: String {
        guard archiveHours > 0 else { return "Close all open tabs. Pin a tab to keep it." }
        let period = archiveHours % 24 == 0 ? "\(archiveHours / 24) day\(archiveHours == 24 ? "" : "s")" : "\(archiveHours) hours"
        return "Close all open tabs. Unused open tabs are archived after \(period) (Library › Archive); pin a tab to keep it."
    }
}

/// Empty-section hint. At rest it is just a line of text; the dashed drop outline only
/// appears while a tab is being dragged, so an empty Pinned area doesn't read as a permanent box.
private struct DropHint: View {
    let text: String
    let targeted: Bool
    let dragging: Bool

    var body: some View {
        Text(text)
            .font(DS.Font.sidebarSecondary)
            .foregroundStyle(targeted ? Color.accentColor : (dragging ? DS.Palette.textSecondary : DS.Palette.textTertiary))
            .frame(maxWidth: .infinity)
            .frame(height: DS.Sidebar.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                    .strokeBorder(targeted ? Color.accentColor.opacity(0.6) : DS.Palette.textTertiary.opacity(0.5),
                                  style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .opacity(dragging ? 1 : 0)
            )
            .animation(DS.Motion.hover, value: targeted)
            .animation(DS.Motion.hover, value: dragging)
    }
}

private struct FolderRow: View {
    let name: String
    let collapsed: Bool
    let toggle: () -> Void
    let onDrop: (SidebarDropItem) -> Void
    @State private var hovering = false
    @State private var dropTargeted = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: collapsed ? "folder" : "folder.fill")
                .font(.system(size: DS.Icon.inline))
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(width: DS.Sidebar.favicon)
            Text(name)
                .font(DS.Font.tabTitle)
                .foregroundStyle(DS.Palette.rowText)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: DS.Spacing.xxs)
            Image(systemName: "chevron.right")
                .font(.system(size: DS.Icon.micro, weight: .semibold))
                .rotationEffect(.degrees(collapsed ? 0 : 90))
                .foregroundStyle(DS.Palette.textTertiary)
        }
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: DS.Sidebar.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: DS.Sidebar.rowRadius, style: .continuous)
                .fill(dropTargeted ? Color.accentColor.opacity(0.12) : (hovering ? DS.Palette.sidebarHover : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: toggle)
        .sidebarDrop("folder", isTargeted: $dropTargeted, perform: onDrop)
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.hover, value: dropTargeted)
    }
}

private struct NewTabRow: View {
    @EnvironmentObject private var state: BrowserState
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: DS.Icon.inline, weight: .medium))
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
    let onDrop: (SidebarDropItem) -> Void
    @Environment(\.anchorsIconPicker) private var anchorsIconPicker
    @State private var hovering = false
    @State private var dropTargeted = false

    /// Inline editing only happens in the docked sidebar; elsewhere a sheet edits the name.
    private var isRenaming: Bool { anchorsIconPicker && state.renamingTabID == tab.id }

    private var showsIconPicker: Binding<Bool> {
        Binding(
            get: { anchorsIconPicker && state.iconPickerTabID == tab.id },
            set: { if !$0 && state.iconPickerTabID == tab.id { state.hideIconPicker() } }
        )
    }

    /// Selected is full strength; the rest are quieter but readable. Whether a tab's page is
    /// loaded or sleeping is not shown: after a restart every tab sleeps, and marking all of
    /// them made the whole list noisy.
    private var titleColor: Color {
        isSelected ? DS.Palette.textPrimary : DS.Palette.rowText
    }

    var body: some View {
        HStack(spacing: 10) {
            if tab.hasLeftPinnedURL {
                PinnedResetButton(tab: tab, dimmed: false)
            } else {
                TabIconView(tab: tab, size: DS.Sidebar.favicon)
            }
            if tab.hasLeftPinnedURL {
                // Arc's "/": this pinned tab is somewhere other than its pinned page.
                Text("/")
                    .font(DS.Font.tabTitle)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .padding(.horizontal, -4)
            }
            if isRenaming {
                TabNameField(tab: tab)
            } else {
                StableWeightTitle(text: tab.displayTitle, selected: isSelected)
                    .foregroundStyle(titleColor)
            }
            Spacer(minLength: DS.Spacing.xxs)
            if isSplitPartner {
                Image(systemName: "rectangle.split.2x1")
                    .font(.system(size: DS.Icon.micro + 1))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            if hovering && !isRenaming {
                Button {
                    withAnimation(DS.Motion.standard) { state.closeTab(tab) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: DS.Icon.micro, weight: .semibold))
                        .frame(width: 20, height: 20)
                        .background(
                            RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                                .fill(DS.Palette.sidebarHover)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(DS.Palette.textSecondary)
                .help(tab.isPinned ? "Close Pinned Tab" : "Close  ⌘W")
                .transition(.opacity)
            } else if tab.loadIndicator.isVisible && !tab.loadIndicator.isFinishing && !isSelected {
                // The selected tab's load shows in the address pill; this marks background tabs.
                LoadArc()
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
            guard !isRenaming else { return }
            withAnimation(DS.Motion.quick) { state.select(tab) }
        }
        // Simultaneous, so a single click still selects right away.
        .simultaneousGesture(TapGesture(count: 2).onEnded {
            if anchorsIconPicker { state.beginRename(tab) }
        })
        .onDrag {
            TabDrag.itemProvider(for: tab, state: state)
        } preview: {
            DragPreview(title: tab.displayTitle, faviconURL: tab.isPrivate ? nil : tab.faviconURL,
                        pageURL: tab.isPrivate ? nil : tab.url,
                        customIcon: tab.customIcon, customIconColor: tab.customIconColor)
        }
        .sidebarDrop("tab-row", isTargeted: $dropTargeted, perform: onDrop)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier((tab.isPrivate ? "private-tab-" : (tab.isPinned ? "pinned-tab-" : "today-tab-")) + tab.displayTitle)
        .contextMenu {
            if tab.isPrivate {
                PrivateTabContextMenu(tab: tab)
            } else {
                TabContextMenu(tab: tab)
            }
        }
        .popover(isPresented: showsIconPicker, arrowEdge: .trailing) {
            TabIconPicker(tab: tab)
                .environmentObject(state)
        }
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.quick, value: isSelected)
        .animation(DS.Motion.hover, value: dropTargeted)
    }
}

/// Inline name editor in a tab row. Return saves, Escape cancels, clicking elsewhere saves.
/// Clearing the name goes back to the page title.
private struct TabNameField: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    @State private var text = ""
    @State private var cancelled = false
    @FocusState private var focused: Bool

    var body: some View {
        TextField(tab.pageTitle, text: $text)
            .textFieldStyle(.plain)
            .font(DS.Font.rowEmphasized)
            .foregroundStyle(DS.Palette.textPrimary)
            .focused($focused)
            .onSubmit { state.rename(tab, to: text) }
            .onExitCommand {
                cancelled = true
                state.cancelRename()
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused && !cancelled && state.renamingTabID == tab.id {
                    state.rename(tab, to: text)
                }
            }
            .onAppear {
                text = tab.displayTitle
                focused = true
            }
            // The row can go away mid-edit (sidebar hidden, window narrowed): keep what was typed.
            .onDisappear {
                if !cancelled && state.renamingTabID == tab.id { state.rename(tab, to: text) }
            }
            .accessibilityIdentifier("rename-tab-field")
    }
}

/// Used when there's no docked sidebar to edit in (sidebar hidden or window too narrow).
struct RenameTabSheet: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    @State private var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text("Rename Tab")
                .font(DS.Font.title)
            TextField(tab.pageTitle, text: $text)
                .textFieldStyle(.roundedBorder)
                .frame(width: 320)
                .onSubmit { state.rename(tab, to: text) }
            HStack {
                if tab.customTitle != nil {
                    Button("Use Page Title") { state.rename(tab, to: nil) }
                }
                Spacer()
                Button("Cancel", role: .cancel) { state.cancelRename() }
                    .keyboardShortcut(.cancelAction)
                Button("Rename") { state.rename(tab, to: text) }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Spacing.lg)
        .onAppear { text = tab.displayTitle }
    }
}

/// A pinned tab's icon once it has left its pinned page. Hovering turns it into a
/// "back" arrow; clicking takes the tab back to the pinned URL (Arc's reset).
private struct PinnedResetButton: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    let dimmed: Bool
    @State private var hovering = false

    var body: some View {
        Button {
            withAnimation(DS.Motion.quick) { state.resetPinnedTab(tab) }
        } label: {
            ZStack {
                if hovering {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(width: 18, height: 18)
                        .background(Circle().fill(DS.Palette.itemHover))
                        .transition(.opacity)
                } else {
                    TabIconView(tab: tab, size: 16)
                        .opacity(dimmed ? 0.6 : 1)
                        .saturation(dimmed ? 0.5 : 1)
                        .transition(.opacity)
                }
            }
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .help("Back to pinned URL: \(tab.pinnedURL?.host() ?? "")")
        .accessibilityLabel("Back to Pinned URL")
        .accessibilityIdentifier("reset-pinned-" + tab.displayTitle)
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
        if tab.isPinned {
            Button {
                withAnimation(DS.Motion.quick) { state.resetPinnedTab(tab) }
            } label: {
                Label("Back to Pinned URL", systemImage: "arrow.uturn.backward")
            }
            .disabled(!tab.hasLeftPinnedURL)
            Button { state.setPinnedURLToCurrentPage(tab) } label: {
                Label("Set Pinned URL to This Page", systemImage: "pin.circle")
            }
            .disabled(!tab.hasLeftPinnedURL)
        }
        Button { state.addToFavorites(tab) } label: { Label("Add to Favorites", systemImage: "star") }
        Button { state.beginRename(tab) } label: { Label("Rename Tab…", systemImage: "pencil") }
        if tab.customTitle != nil {
            Button { state.rename(tab, to: nil) } label: { Label("Use Page Title", systemImage: "arrow.counterclockwise") }
        }
        Button { state.showIconPicker(for: tab) } label: { Label("Change Icon…", systemImage: "face.smiling") }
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
        if tab.isPinned && !tab.isAsleep {
            Button {
                withAnimation(DS.Motion.standard) { state.unloadTab(tab) }
            } label: {
                Label("Unload Tab", systemImage: "minus.circle")
            }
        }
        Button {
            withAnimation(DS.Motion.standard) { state.archiveTab(tab) }
        } label: {
            Label("Archive Tab", systemImage: "archivebox")
        }
        Button(role: .destructive) {
            withAnimation(DS.Motion.standard) { state.closeTab(tab) }
        } label: {
            Label("Close Tab", systemImage: "xmark")
        }
    }
}

/// A private tab's menu: nothing that would save it (pin, favorites, spaces, archive).
struct PrivateTabContextMenu: View {
    @EnvironmentObject private var state: BrowserState
    let tab: BrowserTab

    var body: some View {
        Button { state.beginRename(tab) } label: { Label("Rename Tab…", systemImage: "pencil") }
        Button {
            if let url = tab.url { copyToPasteboard(url.absoluteString) }
        } label: {
            Label("Copy Link", systemImage: "link")
        }
        .disabled(tab.url == nil)
        Button { state.duplicate(tab) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            .disabled(tab.url == nil)
        Divider()
        Button(role: .destructive) {
            withAnimation(DS.Motion.standard) { state.closeTab(tab) }
        } label: {
            Label("Close Tab", systemImage: "xmark")
        }
        Button(role: .destructive) {
            withAnimation(DS.Motion.standard) { state.closeAllPrivateTabs() }
        } label: {
            Label("Close All Private Tabs", systemImage: "eyeglasses")
        }
    }
}

func copyToPasteboard(_ string: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
}

/// A row title that changes weight with selection without moving: it reserves the width of the
/// medium weight, so going regular ↔ medium never shifts the text or changes where it truncates.
private struct StableWeightTitle: View {
    let text: String
    let selected: Bool

    var body: some View {
        Text(text)
            .font(DS.Font.tabTitleSelected)
            .lineLimit(1)
            .truncationMode(.tail)
            .hidden()
            .overlay(alignment: .leading) {
                Text(text)
                    .font(selected ? DS.Font.tabTitleSelected : DS.Font.tabTitle)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
    }
}
