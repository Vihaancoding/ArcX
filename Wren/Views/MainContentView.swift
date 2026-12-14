import SwiftUI
import AppKit

/// How the summary panel fits beside the page. The window can be as narrow as 760 pt, which
/// with a wide sidebar leaves well under 500 pt for the page: the panel narrows first, and when
/// even a narrow panel would squeeze the page (or the two split panes) below their minimum, it
/// floats over the page's trailing edge instead, so nothing is clipped and the window's minimum
/// size never grows.
enum ContentLayout {
    /// The narrowest a split pane gets.
    static let splitPaneMinWidth: CGFloat = 160
    /// The narrowest the page gets with the summary panel beside it.
    static let pageMinWidth: CGFloat = 200
    static let summaryWidth: CGFloat = 300
    static let summaryMinWidth: CGFloat = 200

    struct Summary: Equatable {
        var width: CGFloat
        /// True: drawn over the page instead of beside it.
        var floats: Bool
    }

    static func summary(available: CGFloat, split: Bool) -> Summary {
        let page = split ? splitPaneMinWidth * 2 + 1 : pageMinWidth
        let beside = min(summaryWidth, available - page - 0.5)
        if beside >= summaryMinWidth { return Summary(width: beside, floats: false) }
        return Summary(width: max(0, min(summaryWidth, available - DS.Spacing.xl * 2)), floats: true)
    }
}

/// Rounded web content area. Shows one tab, or two tabs side by side in split view.
struct MainContentView: View {
    @EnvironmentObject private var state: BrowserState
    @State private var contentWidth: CGFloat = 1000

    var body: some View {
        let summary = ContentLayout.summary(available: contentWidth, split: state.splitTab != nil)
        VStack(spacing: 0) {
            if state.findBarVisible {
                FindBar()
                    .transition(.move(edge: .top).combined(with: .opacity))
                Rectangle().fill(DS.Palette.hairline).frame(height: 0.5)
            }
            HStack(spacing: 0) {
                if let space = state.currentSpace {
                    SpaceContent(space: space)
                } else {
                    StartPageView()
                }
                if state.summaryPanelVisible && !summary.floats {
                    Rectangle().fill(DS.Palette.hairline).frame(width: 0.5)
                    SummaryPanel(summarizer: state.summarizer)
                        .frame(width: summary.width)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .overlay(alignment: .trailing) {
                if state.summaryPanelVisible && summary.floats {
                    SummaryPanel(summarizer: state.summarizer)
                        .frame(width: summary.width)
                        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                                .strokeBorder(DS.Palette.floatingEdge, lineWidth: DS.Border.hairline)
                        )
                        .shadow(color: DS.Palette.shadow, radius: 12, x: -2)
                        .padding(DS.Spacing.xs)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                contentWidth = width
            }
            if let panel = state.devPanel, state.briefing.developerMode {
                DeveloperPanel(diagnostics: state.diagnostics, selected: panel)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay {
            if state.briefingVisible {
                BriefingView(workspace: state.workspace, feeds: state.feeds, agenda: state.agenda,
                             focus: state.focus, limits: state.limits, screenTime: state.screenTime)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .bottom) {
            if let notice = state.notice {
                NoticeToast(text: notice)
                    .padding(.bottom, DS.Spacing.xl)
                    .transition(.opacity.combined(with: .offset(y: 6)))
            }
        }
        .animation(DS.Motion.quick, value: state.notice)
        .overlay(alignment: .topTrailing) {
            if state.zoomHUDVisible, let tab = state.selectedTab {
                ZoomHUD(tab: tab)
                    .padding(DS.Spacing.sm)
                    .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .topTrailing)))
            }
        }
        .animation(DS.Motion.quick, value: state.zoomHUDVisible)
        .overlay {
            if let peek = state.peekTab {
                PeekOverlay(tab: peek)
                    .id(peek.id)
            }
        }
        .background(DS.Palette.content)
        .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
        .shadow(color: DS.Palette.shadow, radius: 3, y: 1)
        .animation(DS.Motion.quick, value: state.findBarVisible)
        .animation(DS.Motion.surface, value: state.peekTab?.id)
    }
}

private struct SpaceContent: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space

    var body: some View {
        let selected = space.selectedTab
        if let selected, let partner = state.splitTab, partner !== selected {
            SplitContentView(primary: selected, secondary: partner)
        } else if let selected {
            TabPane(tab: selected, showsHeader: false)
                .id(selected.id)
        } else {
            StartPageView()
                .transition(.opacity)
        }
    }
}

/// Split view: two tabs side by side, resizable divider.
struct SplitContentView: View {
    @ObservedObject var primary: BrowserTab
    @ObservedObject var secondary: BrowserTab

    var body: some View {
        HSplitView {
            TabPane(tab: primary, showsHeader: true)
                .frame(minWidth: ContentLayout.splitPaneMinWidth, maxWidth: .infinity)
                .id(primary.id)
            TabPane(tab: secondary, showsHeader: true)
                .frame(minWidth: ContentLayout.splitPaneMinWidth, maxWidth: .infinity)
                .id(secondary.id)
        }
    }
}

struct TabPane: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    let showsHeader: Bool

    private var isFocused: Bool { state.selectedTab === tab }

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                HStack(spacing: DS.Spacing.xs) {
                    TabIconView(tab: tab, size: DS.Sidebar.favicon)
                    Text(tab.displayTitle)
                        .font(isFocused ? DS.Font.tabTitleSelected : DS.Font.tabTitle)
                        .foregroundStyle(isFocused ? DS.Palette.textPrimary : DS.Palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: DS.Spacing.xs)
                    Button {
                        if isFocused {
                            state.closeSplit()
                        } else {
                            state.splitTabID = nil
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: DS.Icon.micro, weight: .semibold))
                            .frame(width: 20, height: 20)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .help("Close split view")
                }
                .padding(.horizontal, DS.Spacing.xs)
                .frame(height: 32)
                .background(isFocused ? DS.Palette.itemSelected : DS.Palette.fill)
                .contentShape(Rectangle())
                .onTapGesture { state.select(tab) }
                Divider()
            }

            ZStack(alignment: .top) {
                if let viewport = state.viewport, isFocused, state.briefing.developerMode {
                    ViewportHost(tab: tab, size: viewport)
                } else {
                    WebViewRepresentable(tab: tab)
                }

                if tab.isPrivate && tab.url == nil {
                    PrivateStartPage(tab: tab)
                }

                if let snapshot = tab.snapshot, tab.showSnapshotOverlay || tab.webView == nil {
                    Image(nsImage: snapshot)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .clipped()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                // With the sidebar docked, the address pill shows the load instead.
                if !state.sidebarVisible {
                    LoadingBar(indicator: tab.loadIndicator)
                }
            }
            .overlay(alignment: .topTrailing) {
                PasswordPromptCard(tab: tab)
            }
            .overlay { InterruptionOverlay(tab: tab) }
            .animation(.easeOut(duration: 0.2), value: tab.showSnapshotOverlay)
            .animation(DS.Motion.quick, value: tab.passwordPrompt?.id)
        }
        .onAppear {
            PerfProbe.sinceSwitch("switchToTabPaneAppeared")
            state.wake(tab)
        }
    }
}

/// Chrome-style zoom capsule shown briefly after ⌘= / ⌘- / ⌘0.
private struct ZoomHUD: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Text("\(Int((tab.zoom * 100).rounded()))%")
                .monospacedDigit()
                .frame(minWidth: 40, alignment: .leading)
            Button { state.zoomOut() } label: { Image(systemName: "minus").frame(width: 20, height: 20) }
                .help("Zoom Out  ⌘-")
            Button { state.zoomIn() } label: { Image(systemName: "plus").frame(width: 20, height: 20) }
                .help("Zoom In  ⌘=")
            Button("Reset") { state.resetZoom() }
                .disabled(abs(tab.zoom - 1) < 0.001)
                .help("Actual Size  ⌘0")
        }
        .buttonStyle(.borderless)
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: 32)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: DS.Border.hairline))
        .shadow(color: DS.Palette.shadow, radius: 8, y: 2)
        .onHover { state.setZoomHUDHovered($0) }
        .onDisappear { state.setZoomHUDHovered(false) }
    }
}

struct FindBar: View {
    @EnvironmentObject private var state: BrowserState
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: DS.Icon.inline, weight: .medium))
                .foregroundStyle(DS.Palette.textSecondary)
            TextField("Find on page", text: $state.findText)
                .textFieldStyle(.plain)
                .focused($focused)
                .onSubmit { state.find(backwards: false) }
                .onExitCommand { state.hideFindBar() }
            if state.findNotFound && !state.findText.isEmpty {
                Text("Not found")
                    .font(DS.Font.secondary)
                    .foregroundStyle(.red)
            }
            Button { state.find(backwards: true) } label: {
                Image(systemName: "chevron.up")
                    .font(.system(size: DS.Icon.inline, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Previous (⇧⌘G)")
            Button { state.find(backwards: false) } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: DS.Icon.inline, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help("Next (⌘G)")
            Button("Done") { state.hideFindBar() }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: 36)
        .background(.bar)
        .onAppear { focused = true }
        .onChange(of: state.findFocusToken) { focused = true }
        .onChange(of: state.findText) { state.find(backwards: false, restart: true) }
    }
}
