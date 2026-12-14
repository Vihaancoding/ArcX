import SwiftUI
import AppKit

/// Single unified window: translucent sidebar + rounded content surface.
/// The sidebar docks at every supported window width (the window's minimum is 760pt) and
/// narrows with the window. It leaves the layout when the user hides it, and then slides out
/// over the page from the left edge, carrying its toolbar, Archive and Spaces with it.
struct BrowserWindowView: View {
    @EnvironmentObject private var state: BrowserState
    @State private var peekingSidebar = false
    @State private var peekHovering = false
    @State private var resizingSidebar = false
    @State private var menuTracking = false
    @AppStorage(DS.Sidebar.widthKey) private var preferredSidebarWidth = DS.Sidebar.defaultWidth

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            // Below the window's minimum width, which only happens in odd split-screen setups.
            let compact = width < 720
            // The preferred width, but never more than 40% of the window.
            let sidebarWidth = CGFloat(min(preferredSidebarWidth, max(DS.Sidebar.minWidth, width * 0.4)))
            let showsSidebar = state.sidebarVisible && !compact

            ZStack(alignment: .topLeading) {
                HStack(spacing: 0) {
                    if showsSidebar {
                        SidebarView()
                            .environment(\.anchorsIconPicker, true)
                            .frame(width: sidebarWidth)
                            .overlay(alignment: .trailing) {
                                SidebarResizeHandle(width: $preferredSidebarWidth, isResizing: $resizingSidebar,
                                                    current: sidebarWidth)
                                    .offset(x: DS.Spacing.xs / 2)
                            }
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                    // No toolbar when the sidebar auto-hides: its controls live in the sidebar,
                    // which slides out when you hover the left edge.
                    MainContentView()
                        .padding(.vertical, DS.Spacing.xs)
                        .padding(.trailing, DS.Spacing.xs)
                        .padding(.leading, showsSidebar ? 0 : DS.Spacing.xs)
                }

                if !showsSidebar {
                    // The margin above the page is the only window chrome left: drag the window by it.
                    WindowDragArea()
                        .frame(height: DS.Spacing.xs)
                        .frame(maxWidth: .infinity)

                    // Hover the left edge to reveal the sidebar as an overlay.
                    Color.clear
                        .frame(width: 6)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            if inside { peekingSidebar = true }
                        }

                    if peekingSidebar {
                        SidebarView()
                            .frame(width: sidebarWidth)
                            .overlay(alignment: .trailing) {
                                SidebarResizeHandle(width: $preferredSidebarWidth, isResizing: $resizingSidebar,
                                                    current: sidebarWidth)
                            }
                            // Same space-tinted background as the docked sidebar, on a floating material.
                            .background(SpaceBackground(material: .menu, blendingMode: .withinWindow,
                                                        swipe: state.swipe))
                            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                                    .strokeBorder(DS.Palette.floatingEdge, lineWidth: DS.Border.hairline)
                            )
                            .shadow(color: DS.Palette.shadow, radius: 20, x: 4)
                            .padding(.vertical, DS.Spacing.xs)
                            .padding(.leading, DS.Spacing.xs)
                            .onHover { inside in
                                peekHovering = inside
                                // Keep the overlay open while its edge is being dragged, and while
                                // a menu or the Library popover opened from it is showing: both
                                // pull the pointer out of the sidebar and would dismiss themselves.
                                if !inside && !resizingSidebar && !holdsOverlayOpen { peekingSidebar = false }
                            }
                            .transition(.move(edge: .leading).combined(with: .opacity))
                    }
                }

                if UITestSupport.isActive {
                    Text(state.perfSummary)
                        .font(.system(size: 1))
                        .frame(width: 4, height: 4)
                        .opacity(0.01)
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("perf-summary")
                        .accessibilityLabel(state.perfSummary)
                        .accessibilityValue(state.perfSummary)
                        .allowsHitTesting(false)
                }

                if state.commandBarVisible {
                    CommandBarView(initialText: state.commandBarInitialText,
                                   opensNewTab: state.commandBarOpensNewTab,
                                   scope: state.commandBarScope)
                        .id(state.commandBarToken)
                        .transition(.opacity.combined(with: .offset(y: -6)))
                }

                if state.onboardingVisible {
                    OnboardingView()
                        .transition(.opacity)
                }

                // Waits while the Welcome Tour or the command bar is showing.
                UpdateCardHost(updates: state.updates)
            }
            .animation(DS.Motion.standard, value: showsSidebar)
            // With the sidebar tucked away the traffic lights would sit on the page, so they
            // only show with the sidebar (docked or peeking), like Arc.
            .background(TrafficLights(visible: showsSidebar || peekingSidebar))
            // Without a docked sidebar there's no tab row to anchor a popover to.
            .sheet(isPresented: Binding(
                get: { state.iconPickerTabID != nil && !showsSidebar },
                set: { if !$0 { state.hideIconPicker() } }
            )) {
                if let tab = state.iconPickerTab {
                    TabIconPicker(tab: tab)
                        .environmentObject(state)
                }
            }
            .sheet(isPresented: Binding(
                get: { state.noteDraft != nil },
                set: { if !$0 { state.noteDraft = nil } }
            )) {
                if let draft = state.noteDraft {
                    NoteSheet(workspace: state.workspace, draft: draft)
                        .environmentObject(state)
                }
            }
            .sheet(isPresented: Binding(
                get: { state.sessionNameDraft != nil },
                set: { if !$0 { state.sessionNameDraft = nil } }
            )) {
                if let name = state.sessionNameDraft {
                    SessionNameSheet(name: name)
                        .environmentObject(state)
                }
            }
            .sheet(isPresented: Binding(
                get: { state.renamingTabID != nil && !showsSidebar },
                set: { if !$0 { state.cancelRename() } }
            )) {
                if let tab = state.renamingTab {
                    RenameTabSheet(tab: tab)
                        .environmentObject(state)
                }
            }
        }
        .background {
            WindowBackground()
                .ignoresSafeArea()
        }
        .ignoresSafeArea()
        .animation(DS.Motion.standard, value: peekingSidebar)
        .animation(DS.Motion.surface, value: state.commandBarVisible)
        .onChange(of: state.sidebarVisible) {
            peekingSidebar = false
        }
        .onChange(of: resizingSidebar) {
            if !resizingSidebar && !peekHovering { peekingSidebar = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            menuTracking = true
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
            menuTracking = false
            closeOverlayIfIdle()
        }
        .onChange(of: state.libraryAnchor) {
            if state.libraryAnchor == nil { closeOverlayIfIdle() }
        }
        .onChange(of: state.sidebarHeldOpen) {
            if !state.sidebarHeldOpen { closeOverlayIfIdle() }
        }
        .task {
            state.start()
            if UITestSupport.isActive {
                try? await Task.sleep(for: .milliseconds(300))
                UITestSupport.fitMainWindowToScreen()
                if UITestSupport.scenario == "stress" { state.uiTestWakeSomeTabs() }
            }
        }
    }
}

extension BrowserWindowView {
    fileprivate var holdsOverlayOpen: Bool { menuTracking || state.libraryVisible || state.sidebarHeldOpen }

    /// After a menu or popover closes, the pointer may be anywhere. Give hover tracking a
    /// moment to report that it is back over the overlay before deciding to dismiss it.
    fileprivate func closeOverlayIfIdle() {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            if !peekHovering && !resizingSidebar && !holdsOverlayOpen { peekingSidebar = false }
        }
    }
}

/// Invisible strip on the sidebar's right edge: drag to make the sidebar thinner or wider,
/// double-click to reset.
private struct SidebarResizeHandle: View {
    @Binding var width: Double
    @Binding var isResizing: Bool
    let current: CGFloat
    @State private var startWidth: Double?

    var body: some View {
        Color.clear
            .frame(width: 8)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = startWidth ?? Double(current)
                        startWidth = start
                        isResizing = true
                        width = min(DS.Sidebar.maxWidth, max(DS.Sidebar.minWidth, start + value.translation.width))
                    }
                    .onEnded { _ in
                        startWidth = nil
                        isResizing = false
                    }
            )
            .onTapGesture(count: 2) { width = DS.Sidebar.defaultWidth }
            .help("Drag to resize the sidebar · double-click to reset")
    }
}

/// Window material washed with the current space's theme color. The sidebar is the window
/// background, so the whole sidebar takes on the space's tint.
private struct WindowBackground: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        SpaceBackground(material: .sidebar, blendingMode: .behindWindow, swipe: state.swipe)
    }
}

/// A material washed with the current space's color. During a sidebar swipe it blends toward
/// the color of the space being swiped to, in step with the fingers, so the color never jumps
/// when the swipe lands.
struct SpaceBackground: View {
    @EnvironmentObject private var state: BrowserState
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    @ObservedObject var swipe: SpaceSwipeController

    var body: some View {
        ZStack {
            VisualEffectBackground(material: material, blendingMode: blendingMode)
            // One tint layer per space, always present, and only their opacities change: a space
            // change cross-fades two layers, and a swipe blends them in step with the fingers
            // (at the end of a swipe only the target's layer is left, which is exactly what the
            // background shows once the space has switched). Nothing is inserted or removed, so
            // no layer can be left behind.
            let target = swipe.target
            let currentID = state.currentSpace?.id
            ForEach(state.spaces) { space in
                SpaceTint(space: space)
                    .opacity(opacity(of: space, currentID: currentID, target: target))
                    .allowsHitTesting(false)
            }
        }
        .animation(DS.Motion.tint, value: state.currentSpace?.id)
    }

    private func opacity(of space: Space, currentID: UUID?,
                         target: (space: Space, direction: Int, progress: Double)?) -> Double {
        if space.id == currentID { return 1 - (target?.progress ?? 0) }
        if space.id == target?.space.id { return target?.progress ?? 0 }
        return 0
    }
}

/// The space's color as one eased vertical wash. It is a single gradient with no mask and no
/// compositing filter, so it paints in one pass and cross-fades cleanly between spaces.
struct SpaceTint: View {
    @ObservedObject var space: Space
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let wash = DS.Tint.wash(space.color)
        ZStack {
            LinearGradient(stops: DS.Tint.stops(wash, top: dark ? DS.Tint.topDark : DS.Tint.topLight,
                                                bottom: dark ? DS.Tint.bottomDark : DS.Tint.bottomLight),
                           startPoint: .top, endPoint: .bottom)
            if dark {
                LinearGradient(stops: DS.Tint.stops(.black, top: 0, bottom: DS.Tint.shadeDark),
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .animation(DS.Motion.tint, value: space.colorHex)
    }
}

/// Shows or hides the window's close / minimize / zoom buttons.
private struct TrafficLights: NSViewRepresentable {
    let visible: Bool

    func makeNSView(context: Context) -> TrafficLightsView {
        TrafficLightsView()
    }

    func updateNSView(_ view: TrafficLightsView, context: Context) {
        view.visible = visible
    }
}

final class TrafficLightsView: NSView {
    var visible = true {
        didSet { if visible != oldValue { apply() } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        apply()
    }

    private func apply() {
        guard let window else { return }
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(kind)?.isHidden = !visible
        }
    }
}
