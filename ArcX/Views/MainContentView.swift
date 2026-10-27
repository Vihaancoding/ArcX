import SwiftUI
import AppKit

/// Rounded web content area. Shows one tab, or two tabs side by side in split view.
struct MainContentView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        VStack(spacing: 0) {
            if state.findBarVisible {
                FindBar()
                    .transition(.move(edge: .top).combined(with: .opacity))
                Rectangle().fill(DS.Palette.hairline).frame(height: 0.5)
            }
            if let space = state.currentSpace {
                SpaceContent(space: space)
            } else {
                StartPageView()
            }
        }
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
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                .strokeBorder(DS.Palette.hairline, lineWidth: 0.5)
        )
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
                .frame(minWidth: 280, maxWidth: .infinity)
                .id(primary.id)
            TabPane(tab: secondary, showsHeader: true)
                .frame(minWidth: 280, maxWidth: .infinity)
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
                WebViewRepresentable(tab: tab)

                if let snapshot = tab.snapshot, tab.showSnapshotOverlay || tab.webView == nil {
                    Image(nsImage: snapshot)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                        .clipped()
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }

                if tab.isLoading {
                    LoadingBar(progress: tab.progress)
                }
            }
            .overlay(alignment: .topTrailing) {
                PasswordPromptCard(tab: tab)
            }
            .animation(.easeOut(duration: 0.2), value: tab.showSnapshotOverlay)
            .animation(DS.Motion.quick, value: tab.passwordPrompt?.id)
        }
        .onAppear { state.wake(tab) }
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
        .overlay(Capsule().strokeBorder(DS.Palette.hairline, lineWidth: 0.5))
        .shadow(color: DS.Palette.shadow, radius: 8, y: 2)
        .onHover { state.setZoomHUDHovered($0) }
        .onDisappear { state.setZoomHUDHovered(false) }
    }
}

struct LoadingBar: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(Color.accentColor)
                .frame(width: max(8, proxy.size.width * progress), height: 2)
                .animation(.easeOut(duration: 0.25), value: progress)
        }
        .frame(height: 2)
        .allowsHitTesting(false)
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
