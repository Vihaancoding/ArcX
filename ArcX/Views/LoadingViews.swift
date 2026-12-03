import SwiftUI

/// Page-load feedback, one idea shown in two places so it is never redundant: the address pill
/// fills while its page loads (docked sidebar), and a thin line along the top of the page does
/// the same when the sidebar is hidden or in a Peek. Background tabs get a small arc in their row.
/// All of it follows `BrowserTab.loadIndicator`, which is derived from WebKit's own loading state.

/// A line along the top edge of the page.
struct LoadingBar: View {
    @EnvironmentObject private var state: BrowserState
    let indicator: LoadIndicator

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .fill(state.currentSpace?.color ?? Color.accentColor)
                .frame(width: proxy.size.width * indicator.progress, height: 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(DS.Motion.standard, value: indicator.progress)
        }
        .frame(height: 2)
        .opacity(indicator.isVisible ? 1 : 0)
        .animation(DS.Motion.standard, value: indicator.isVisible)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The address pill's progress: a soft fill of the space's color that grows with the load.
struct LoadProgressFill: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        let indicator = tab.loadIndicator
        GeometryReader { proxy in
            Rectangle()
                .fill((state.currentSpace?.color ?? Color.accentColor).opacity(0.18))
                .frame(width: proxy.size.width * indicator.progress)
                .frame(maxWidth: .infinity, alignment: .leading)
                .animation(DS.Motion.standard, value: indicator.progress)
        }
        .opacity(indicator.isVisible ? 1 : 0)
        .animation(DS.Motion.standard, value: indicator.isVisible)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// An indeterminate arc for a background tab that is still loading. It exists only while the
/// load is shown, so nothing animates when the page is ready.
struct LoadArc: View {
    @State private var spinning = false

    var body: some View {
        Circle()
            .trim(from: 0.08, to: 0.72)
            .stroke(DS.Palette.textSecondary, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .frame(width: 12, height: 12)
            .rotationEffect(.degrees(spinning ? 360 : 0))
            .frame(width: 18, height: 18)
            .onAppear {
                guard !DS.Motion.reducesMotion else { return }
                withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spinning = true }
            }
            .accessibilityLabel("Loading")
    }
}
