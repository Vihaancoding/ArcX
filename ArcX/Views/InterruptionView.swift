import SwiftUI

/// Draws the interruption screen over a tab's page when Focus or a limit applies to it. It watches
/// the Focus, limits and Screen Time objects, so it appears when a limit is crossed and disappears
/// the moment Focus ends or limits are suspended.
struct InterruptionOverlay: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        InterruptionHost(tab: tab, focus: state.focus, limits: state.limits, store: state.screenTime, gate: state.gate)
    }
}

private struct InterruptionHost: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var store: ScreenTimeStore
    @ObservedObject var gate: SiteGate

    var body: some View {
        if let block = state.pageBlock(for: tab) {
            if case .gate(let host) = block {
                GateView(host: host, tab: tab, gate: gate, workspace: state.workspace)
                    .transition(.opacity)
            } else {
                InterruptionView(block: block, tab: tab)
                    .transition(.opacity)
            }
        }
    }
}

private struct InterruptionView: View {
    @EnvironmentObject private var state: BrowserState
    let block: PageBlock
    @ObservedObject var tab: BrowserTab

    var body: some View {
        VStack(spacing: DS.Spacing.md) {
            Image(systemName: symbol)
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(DS.Palette.textSecondary)
            Text(title)
                .font(.title2.weight(.semibold))
                .foregroundStyle(DS.Palette.textPrimary)
            detail
                .font(.callout)
                .foregroundStyle(DS.Palette.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: DS.Spacing.sm) {
                actions
            }
            .padding(.top, DS.Spacing.xs)
        }
        .padding(DS.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DS.Palette.content)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("interruption-screen")
    }

    private var symbol: String {
        if case .focus = block { return "scope" }
        return "hourglass"
    }

    private var title: String {
        switch block {
        case .focus: return "Focus is on"
        case .limit(.daily): return "You’ve reached today’s limit"
        case .limit(.site(let domain)): return "You’ve reached your limit for \(domain)"
        case .gate(let host): return host
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch block {
        case .focus(let host):
            VStack(spacing: 4) {
                Text("\(host) is on your Focus list.")
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if let remaining = state.focus.remaining(at: context.date) {
                        Text("Focus ends in \(ScreenTimeStore.format(remaining)).")
                    } else {
                        Text("Focus stays on until you end it.")
                    }
                }
            }
        case .limit(.daily):
            Text("You set a daily limit of \(ScreenTimeStore.format(TimeInterval(state.limits.dailyMinutes) * 60)). It starts over at midnight. You can continue for a bit, or change the limit in Settings.")
        case .limit(.site(let domain)):
            Text("You set a limit of \(ScreenTimeStore.format(TimeInterval(state.limits.siteMinutes[domain] ?? 0) * 60)) a day for \(domain). It starts over at midnight.")
        case .gate:
            EmptyView()
        }
    }

    @ViewBuilder
    private var actions: some View {
        switch block {
        case .focus(let host):
            Button("Close Tab") { state.closeTab(tab) }
                .buttonStyle(.borderedProminent)
            Button("Allow for 10 Minutes") { state.focus.allow(host: host) }
            Button("End Focus") { state.endFocus() }
        case .limit:
            Button("Close Tab") { state.closeTab(tab) }
                .buttonStyle(.borderedProminent)
            Button("Continue for 15 Minutes") { state.limits.suspend(minutes: 15); state.screenTimeTracker.refresh() }
            SettingsLink { Text("Change Limits…") }
        case .gate:
            EmptyView()
        }
    }
}

/// Sidebar status under the address field: Focus (with time left and a way out) and a gentle
/// heads-up when a limit is close. Nothing is shown when neither applies.
struct StatusPills: View {
    @EnvironmentObject private var state: BrowserState
    let tab: BrowserTab?

    var body: some View {
        StatusPillsContent(tab: tab, focus: state.focus, limits: state.limits, store: state.screenTime)
    }
}

private struct StatusPillsContent: View {
    @EnvironmentObject private var state: BrowserState
    let tab: BrowserTab?
    @ObservedObject var focus: FocusMode
    @ObservedObject var limits: UsageLimits
    @ObservedObject var store: ScreenTimeStore

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let now = context.date
            let host = tab?.url?.siteHost
            VStack(spacing: DS.Spacing.xxs) {
                if focus.isActive(at: now) {
                    pill(symbol: "scope", text: focusText(at: now), actionTitle: "End") { state.endFocus() }
                        .accessibilityIdentifier("focus-pill")
                }
                if case .approaching(let remaining, let scope) = limits.verdict(host: host, store: store, now: now) {
                    pill(symbol: "hourglass", text: "\(scopeName(scope)) · \(ScreenTimeStore.format(remaining)) left",
                         actionTitle: nil, action: {})
                        .accessibilityIdentifier("limit-pill")
                }
            }
        }
    }

    private func focusText(at now: Date) -> String {
        if let remaining = focus.remaining(at: now) { return "Focus · \(ScreenTimeStore.format(remaining)) left" }
        return "Focus is on"
    }

    private func scopeName(_ scope: UsageLimits.Scope) -> String {
        switch scope {
        case .daily: return "Daily limit"
        case .site(let domain): return domain
        }
    }

    private func pill(symbol: String, text: String, actionTitle: String?, action: @escaping () -> Void) -> some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: symbol)
                .font(.system(size: DS.Icon.inline, weight: .medium))
            Text(text)
                .font(DS.Font.sidebarSecondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(.plain)
                    .font(DS.Font.sidebarSecondary.weight(.medium))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, DS.Sidebar.rowPadding)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: DS.Sidebar.pillRadius, style: .continuous).fill(DS.Palette.sidebarPill))
        .padding(.horizontal, DS.Sidebar.gap)
        .padding(.bottom, DS.Sidebar.gap)
    }
}
