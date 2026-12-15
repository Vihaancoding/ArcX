import SwiftUI
import AppKit

/// One page of the Welcome Tour. Raw values are saved as the last step reached, so keep them stable.
enum OnboardingStep: String, CaseIterable, Identifiable {
    // The first-run path, and the "Coming from Arc or Dia" import step.
    case welcome, commandBar, pinTab, importArc, ready
    // "More tips": optional, from the last page or the welcome page.
    case sidebar, spaces, peekAndSplit, research, briefing, privacy
    // The AI page: part of the first-run path.
    case summarise

    struct Shortcut: Hashable {
        let keys: String
        /// What VoiceOver reads for `keys`, which it reads poorly as symbols.
        let spoken: String
        let label: String

        /// Accessibility identifier suffix, from the label ("Split view" → "split-view").
        var identifier: String {
            label.lowercased()
                .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                .joined(separator: "-")
        }
    }

    /// Something the user does for real to complete a "Try it" step.
    enum Action: String, Hashable {
        case openCommandBar, pinTab, summarise

        var instruction: String {
            switch self {
            case .openCommandBar: "Try it: press ⌘T to open the command bar."
            case .pinTab: "Try it: open a site, then press ⌘D or right-click its tab and choose Pin Tab."
            case .summarise: "Try it: open any article, then press ⌥⌘S."
            }
        }

        var spokenInstruction: String {
            switch self {
            case .openCommandBar: "Try it: press Command T to open the command bar."
            case .pinTab: "Try it: open a site, then press Command D or right-click its tab and choose Pin Tab."
            case .summarise: "Try it: open any article, then press Option Command S."
            }
        }

        var doneMessage: String {
            switch self {
            case .openCommandBar: "Done: you opened the command bar."
            case .pinTab: "Done: you pinned a tab."
            case .summarise: "Done: you opened a summary."
            }
        }
    }

    var id: String { rawValue }

    /// SF Symbol for the page. The welcome page shows the app icon instead.
    var symbol: String {
        switch self {
        case .welcome: "hand.wave"
        case .commandBar: "magnifyingglass"
        case .pinTab: "pin"
        case .importArc: "square.and.arrow.down"
        case .ready: "checkmark.circle.fill"
        case .sidebar: "sidebar.left"
        case .spaces: "square.grid.2x2"
        case .peekAndSplit: "rectangle.split.2x1"
        case .privacy: "lock.shield"
        case .summarise: "list.bullet.rectangle"
        case .research: "quote.bubble"
        case .briefing: "sun.horizon"
        }
    }

    var title: String {
        switch self {
        case .welcome: "Welcome to Wren"
        case .commandBar: "Go anywhere from one box"
        case .pinTab: "Pin what you keep coming back to"
        case .importArc: "Bring your Arc, Dia or ArcX setup across"
        case .ready: "You're all set"
        case .sidebar: "Everything is in the sidebar"
        case .spaces: "Spaces keep your life apart"
        case .peekAndSplit: "Peek and split view"
        case .privacy: "Private by default"
        case .summarise: "Summarise any page"
        case .research: "Capture while you browse"
        case .briefing: "Start the day with a briefing"
        }
    }

    /// The one benefit-led sentence each page leads with (about 100 characters or less).
    var lead: String {
        switch self {
        case .welcome:
            "A calm, native browser for your Mac. Start browsing now, or learn the basics in a minute."
        case .commandBar:
            "Find open tabs, bookmarks, history and commands, or search the web, from one box."
        case .pinTab:
            "Pinned tabs stay at the top of the sidebar and remember the page you pinned."
        case .importArc:
            "Import bookmarks and history from Arc, Dia or ArcX, and Spaces and tabs from Arc or ArcX."
        case .ready:
            "Open a new tab and go to the site you use most."
        case .sidebar:
            "Navigation, the address pill, favorites and your tabs all live on the left."
        case .spaces:
            "Group tabs and favorites into Spaces, each with its own color."
        case .peekAndSplit:
            "Glance at a link in a floating Peek, or put two pages side by side."
        case .privacy:
            "Known ad and tracker domains are blocked, and passwords are saved only in your Keychain."
        case .summarise:
            "Get three key points from any page. By default it runs on your own Mac."
        case .research:
            "Save quotes and notes, and copy a ready-made citation, without leaving the page."
        case .briefing:
            "One page with your feeds, calendar and screen time. You choose what it shows."
        }
    }

    /// Extra detail. Only the import step and the optional "More tips" pages have any.
    var detail: String? {
        switch self {
        case .importArc:
            "Nothing is uploaded. ArcX is this app’s old name; its saved passwords come across too, but website logins don’t. You can import again later from the File menu."
        case .summarise:
            "Summaries use Ollama on this Mac. To use Anthropic’s cloud instead, add your own key in Settings › Summaries. The page’s text is then sent to Anthropic."
        case .research:
            "Add a note to a page, save it to your reading queue, or copy its citation in MLA, APA or Harvard style."
        case .briefing:
            "Turn feeds, Your Day (calendar and reminders) and Screen Time on or off in Settings › Briefing."
        case .sidebar:
            "Hide it for a full-width page, then hover the left edge to bring it back. Tabs you leave alone move to the Archive after 12 hours by default, and you can get them back."
        case .spaces:
            "Give a Space its own profile and its logins and cookies stay apart from your other Spaces."
        case .privacy:
            "Sites ask before using your camera, microphone or location. A private tab (⇧⌘N) keeps no history or cookies, though sites and your network can still see your visits."
        default:
            nil
        }
    }

    /// The real action that completes this page, for "Try it" pages.
    var tryIt: Action? {
        switch self {
        case .commandBar: .openCommandBar
        case .pinTab: .pinTab
        case .summarise: .summarise
        default: nil
        }
    }

    var shortcuts: [Shortcut] {
        switch self {
        case .welcome, .importArc, .ready: []
        case .summarise:
            [Shortcut(keys: "⌥⌘S", spoken: "Option Command S", label: "Summarise this page")]
        case .research:
            [Shortcut(keys: "⌥⌘N", spoken: "Option Command N", label: "Quick capture"),
             Shortcut(keys: "⌥⌘C", spoken: "Option Command C", label: "Copy a citation for this page")]
        case .briefing:
            [Shortcut(keys: "⇧⌘B", spoken: "Shift Command B", label: "Open the Morning Briefing")]
        case .commandBar:
            [Shortcut(keys: "⌘T", spoken: "Command T", label: "New tab and command bar"),
             Shortcut(keys: "⌘K", spoken: "Command K", label: "Command bar, from anywhere")]
        case .pinTab:
            [Shortcut(keys: "⌘D", spoken: "Command D", label: "Pin or unpin this tab")]
        case .sidebar:
            [Shortcut(keys: "⌘S", spoken: "Command S", label: "Hide or show the sidebar"),
             Shortcut(keys: "⇧⌘T", spoken: "Shift Command T", label: "Reopen the last closed tab")]
        case .spaces:
            [Shortcut(keys: "⌃1…9", spoken: "Control 1 through 9", label: "Go to a Space"),
             Shortcut(keys: "⇧⌘P", spoken: "Shift Command P", label: "Pick a Space"),
             Shortcut(keys: "Swipe", spoken: "Two-finger swipe", label: "Two fingers over the sidebar")]
        case .peekAndSplit:
            [Shortcut(keys: "⇧-click", spoken: "Shift click", label: "Peek at a link"),
             Shortcut(keys: "⌘O", spoken: "Command O", label: "Keep it as a tab, while a Peek is open"),
             Shortcut(keys: "⌃⇧=", spoken: "Control Shift Equals", label: "Split view")]
        case .privacy:
            [Shortcut(keys: "⇧⌘N", spoken: "Shift Command N", label: "New private tab"),
             Shortcut(keys: "⌘,", spoken: "Command Comma", label: "Open Settings"),
             Shortcut(keys: "⌘Y", spoken: "Command Y", label: "History and bookmarks")]
        }
    }
}

/// A route through the tour. Only the short paths run on first launch; the rest is opt-in.
enum OnboardingPath: Equatable {
    /// "New to Wren": a welcome page, two "Try it" steps and one first action.
    case newUser
    /// "Coming from Arc": straight to the import step.
    case arc
    /// "More tips": Spaces and profiles, Peek and split view, capture and citations, the briefing, privacy.
    case tips

    var steps: [OnboardingStep] {
        switch self {
        case .newUser: [.welcome, .commandBar, .pinTab, .summarise, .ready]
        case .arc: [.welcome, .importArc, .ready]
        case .tips: [.sidebar, .spaces, .peekAndSplit, .research, .briefing, .privacy]
        }
    }
}

/// Whether the tour has been seen, the last step reached and how it ended. Stored only in this
/// Mac's preferences: nothing is sent anywhere. The defaults are injectable so tests never touch
/// the real preferences.
struct OnboardingProgress {
    /// How the tour last ended.
    enum Outcome: String, CaseIterable {
        /// Reached the end of a path.
        case finished
        /// Closed with the close button, or "Start Browsing" on the welcome page.
        case skipped
        /// Closed with Esc.
        case escaped
        /// Opened Import from Arc or Import from Dia.
        case imported
        /// Never shown: the install already had saved data when the tour was added.
        case existingInstall
    }

    static let completedKey = "onboardingCompleted"
    static let lastStepKey = "onboardingLastStep"
    static let outcomeKey = "onboardingOutcome"

    let defaults: UserDefaults

    var isCompleted: Bool { defaults.bool(forKey: Self.completedKey) }

    /// The last page shown, in the latest run of the tour.
    var lastStep: OnboardingStep? {
        defaults.string(forKey: Self.lastStepKey).flatMap(OnboardingStep.init(rawValue:))
    }

    /// How the tour last ended, or nil while it has never ended.
    var outcome: Outcome? {
        defaults.string(forKey: Self.outcomeKey).flatMap(Outcome.init(rawValue:))
    }

    /// True once the tour has shown at least one page on this Mac.
    var hasStarted: Bool { lastStep != nil }

    func recordStep(_ step: OnboardingStep) {
        defaults.set(step.rawValue, forKey: Self.lastStepKey)
    }

    func markCompleted(_ outcome: Outcome = .finished) {
        defaults.set(true, forKey: Self.completedKey)
        defaults.set(outcome.rawValue, forKey: Self.outcomeKey)
    }

    func reset() {
        for key in [Self.completedKey, Self.lastStepKey, Self.outcomeKey] {
            defaults.removeObject(forKey: key)
        }
    }
}

/// The Welcome Tour: a small card in the bottom-trailing corner. It doesn't block the window, so
/// the sidebar, address pill and page stay usable, and the "Try it" steps advance when the user
/// really opens the command bar or pins a tab.
struct OnboardingView: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow
    @State private var path = OnboardingPath.newUser
    @State private var step = OnboardingStep.welcome
    /// "Try it" actions done while the tour was open.
    @State private var done: Set<OnboardingStep.Action> = []
    @State private var ended = false
    /// Keyboard focus, so Return reaches the card's main button. Clicking the page or the
    /// address pill takes it away, and Return goes there instead.
    @FocusState private var cardFocused: Bool
    @AccessibilityFocusState private var titleFocused: Bool

    private var steps: [OnboardingStep] { path.steps }
    private var index: Int { steps.firstIndex(of: step) ?? 0 }
    private var isLast: Bool { index == steps.count - 1 }
    private var pathActions: [OnboardingStep.Action] { steps.compactMap(\.tryIt) }

    /// Esc closes the tour, except while the command bar, find bar or a Peek is open: those
    /// handle their own Esc.
    private var escapeShortcut: KeyboardShortcut? {
        state.commandBarVisible || state.findBarVisible || state.peekTab != nil ? nil : .cancelAction
    }

    var body: some View {
        card
            .padding(DS.Spacing.lg)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .onAppear {
                state.onboardingProgress.recordStep(step)
                // After the window settles, or the start page's search field takes focus back.
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(250))
                    cardFocused = true
                    titleFocused = true
                }
            }
            .onChange(of: step) { _, newStep in
                state.onboardingProgress.recordStep(newStep)
                titleFocused = true
            }
            .onChange(of: state.commandBarVisible) { _, visible in
                if visible { complete(.openCommandBar) }
            }
            .onChange(of: state.summaryPanelVisible) { _, visible in
                if visible { complete(.summarise) }
            }
            .task { await watchPinnedTabs() }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            header
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                Text(step.lead)
                    .font(.system(size: 14))
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = step.detail {
                    Text(detail)
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !step.shortcuts.isEmpty {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        ForEach(step.shortcuts, id: \.self) { shortcut in
                            shortcutRow(shortcut)
                        }
                    }
                    .padding(.top, DS.Spacing.xxs)
                }
                if let action = step.tryIt {
                    tryItRow(action)
                }
                if step == .welcome {
                    choices
                }
                if step == .importArc {
                    importButtons
                }
                if step == .summarise {
                    Button("Set Up Summaries…") {
                        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                    }
                    .padding(.top, DS.Spacing.xxs)
                    .accessibilityIdentifier("onboarding-summary-settings")
                }
                if step == .ready {
                    Button("Make Wren My Default Browser") { DefaultBrowser.request { _ in } }
                        .padding(.top, DS.Spacing.xxs)
                        .accessibilityIdentifier("onboarding-default-browser")
                }
            }
            .id(step)
            .transition(.opacity)

            progressRow
            buttons

            if step == .ready {
                Text("You can replay this tour any time from Help › Welcome Tour.")
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 340)
        .floatingSurface(shadowRadius: 28)
        .focusable()
        .focusEffectDisabled()
        .focused($cardFocused)
        .onKeyPress(.return) {
            primaryAction()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Welcome Tour")
        .accessibilityIdentifier("onboarding")
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.sm) {
            artwork
            Text(step.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier("onboarding-title")
            Spacer(minLength: 0)
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: DS.Icon.inline, weight: .semibold))
                    .foregroundStyle(DS.Palette.textSecondary)
                    .frame(width: DS.Sidebar.pillButton, height: DS.Sidebar.pillButton)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .keyboardShortcut(escapeShortcut)
            .help("Close the tour (Esc)")
            .accessibilityLabel("Close Tour")
            .accessibilityIdentifier("onboarding-skip")
        }
    }

    @ViewBuilder
    private var artwork: some View {
        if step == .welcome {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
        } else {
            Image(systemName: step.symbol)
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
        }
    }

    /// The first-page choice: the short "New to Wren" path, or straight to the Arc import.
    private var choices: some View {
        VStack(spacing: DS.Spacing.xs) {
            choiceButton(title: "New to Wren", subtitle: "Try the two things that matter most",
                         symbol: "sparkles", identifier: "onboarding-new") { begin(.newUser) }
            choiceButton(title: "Coming from Arc, Dia or ArcX", subtitle: "Import your bookmarks, history and more",
                         symbol: "arrow.down.circle", identifier: "onboarding-from-arc") { begin(.arc) }
        }
        .padding(.top, DS.Spacing.xxs)
    }

    private func choiceButton(title: String, subtitle: String, symbol: String, identifier: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: DS.Spacing.sm) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .foregroundStyle(.tint)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(DS.Font.rowEmphasized)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(subtitle)
                        .font(DS.Font.secondary)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: DS.Icon.micro, weight: .semibold))
                    .foregroundStyle(DS.Palette.textTertiary)
            }
            .padding(.horizontal, DS.Spacing.sm)
            .padding(.vertical, DS.Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.fill, in: RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }

    private func shortcutRow(_ shortcut: OnboardingStep.Shortcut) -> some View {
        HStack(spacing: DS.Spacing.sm) {
            Text(shortcut.keys)
                .font(DS.Font.shortcut)
                .foregroundStyle(DS.Palette.textPrimary)
                .padding(.horizontal, DS.Spacing.xs)
                .frame(minWidth: 56, minHeight: 22)
                .background(DS.Palette.fill,
                            in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))
            Text(shortcut.label)
                .font(DS.Font.body)
                .foregroundStyle(DS.Palette.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(shortcut.label): \(shortcut.spoken)")
        .accessibilityIdentifier("onboarding-shortcut-\(shortcut.identifier)")
    }

    private func tryItRow(_ action: OnboardingStep.Action) -> some View {
        let isDone = done.contains(action)
        return HStack(alignment: .top, spacing: DS.Spacing.xs) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "hand.point.up.left")
                .font(.system(size: DS.Icon.inline + 1, weight: .medium))
                .foregroundStyle(isDone ? Color.green : Color.accentColor)
            Text(isDone ? action.doneMessage : action.instruction)
                .font(DS.Font.body)
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(DS.Spacing.sm)
        .background(DS.Palette.fill, in: RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isDone ? action.doneMessage : action.spokenInstruction)
        .accessibilityIdentifier("onboarding-try-\(action.rawValue)")
    }

    /// Page dots, plus how many "Try it" actions are done on a path that has them.
    private var progressRow: some View {
        HStack(spacing: DS.Spacing.sm) {
            HStack(spacing: DS.Spacing.xs) {
                ForEach(Array(steps.enumerated()), id: \.element) { offset, page in
                    Circle()
                        .fill(page == step ? DS.Palette.textPrimary : DS.Palette.textTertiary.opacity(0.4))
                        .frame(width: 6, height: 6)
                        .accessibilityElement()
                        .accessibilityLabel("Step \(offset + 1) of \(steps.count)")
                        .accessibilityAddTraits(page == step ? .isSelected : [])
                        .accessibilityIdentifier("onboarding-dot-\(offset + 1)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("onboarding-dots")
            Spacer(minLength: 0)
            if !pathActions.isEmpty && step != .welcome {
                let count = pathActions.filter { done.contains($0) }.count
                Text("Tried \(count) of \(pathActions.count)")
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .accessibilityIdentifier("onboarding-tried")
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        HStack(spacing: DS.Spacing.xs) {
            if step == .welcome || step == .ready {
                Button("More Tips") { begin(.tips) }
                    .accessibilityIdentifier("onboarding-more-tips")
            } else if index > 0 {
                Button("Back") { go(-1) }
                    .accessibilityIdentifier("onboarding-back")
            }
            Spacer(minLength: 0)
            if step == .importArc {
                Button("Continue") { go(1) }
                    .accessibilityIdentifier("onboarding-next")
            } else {
                Button(primaryTitle) { primaryAction() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("onboarding-next")
            }
        }
    }

    private var primaryTitle: String {
        switch step {
        case .welcome: return "Start Browsing"
        case .ready: return "Open a New Tab"
        default:
            if let action = step.tryIt, !done.contains(action) { return "Skip This Step" }
            return isLast ? "Done" : "Next"
        }
    }

    /// Return on the focused card does what the prominent button does. On the welcome page that
    /// is the low-friction choice, "Start Browsing"; the tour itself is opt-in.
    private func primaryAction() {
        switch step {
        case .welcome:
            end(.skipped)
        case .importArc:
            importFromArc()
        case .ready:
            end(.finished)
            state.showCommandBar(newTab: true)
        default:
            if isLast { end(.finished) } else { go(1) }
        }
    }

    private func begin(_ newPath: OnboardingPath) {
        let target = newPath.steps.first(where: { $0 != .welcome }) ?? newPath.steps[0]
        withAnimation(DS.Motion.standard) {
            path = newPath
            step = target
        }
        announce(target)
    }

    private func go(_ delta: Int, prefix: String? = nil) {
        let target = index + delta
        guard steps.indices.contains(target) else { return }
        let next = steps[target]
        withAnimation(DS.Motion.standard) { step = next }
        announce(next, prefix: prefix)
    }

    /// Records a real action. On its own "Try it" page, the tour moves on by itself.
    private func complete(_ action: OnboardingStep.Action) {
        guard !ended, !done.contains(action) else { return }
        done.insert(action)
        if step.tryIt == action {
            go(1, prefix: action.doneMessage)
        }
    }

    /// Watches for a tab that becomes pinned while the tour is open (⌘D, the context menu or a drag).
    private func watchPinnedTabs() async {
        var known = state.pinnedTabIDs
        for await _ in state.pinnedTabsChanged.values {
            let now = state.pinnedTabIDs
            if !now.subtracting(known).isEmpty { complete(.pinTab) }
            known = now
        }
    }

    private func importFromArc() {
        openWindow(id: "arc-import")
        end(.imported)
    }

    private func importFromArcX() {
        openWindow(id: "arcx-import")
        end(.imported)
    }

    private func importFromDia() {
        openWindow(id: "dia-import")
        end(.imported)
    }

    /// The importers, side by side. Return picks Arc.
    private var importButtons: some View {
        HStack(spacing: DS.Spacing.xs) {
            Button("Import from Arc…") { importFromArc() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("onboarding-import")
            Button("Import from Dia…") { importFromDia() }
                .accessibilityIdentifier("onboarding-import-dia")
            Button("ArcX…") { importFromArcX() }
                .help("Import from ArcX, the old name of this app")
                .accessibilityIdentifier("onboarding-import-arcx")
        }
        .padding(.top, DS.Spacing.xxs)
    }

    /// The close button or Esc. Esc arrives as the key event behind the button's shortcut.
    private func close() {
        end(NSApp.currentEvent?.type == .keyDown ? .escaped : .skipped)
    }

    private func end(_ outcome: OnboardingProgress.Outcome) {
        guard !ended else { return }
        ended = true
        withAnimation(DS.Motion.surface) { state.finishOnboarding(outcome) }
    }

    /// Tells VoiceOver about the new page, since the card changes without moving the window.
    private func announce(_ page: OnboardingStep, prefix: String? = nil) {
        let text = [prefix, page.title, page.lead].compactMap { $0 }.joined(separator: " ")
        AccessibilityNotification.Announcement(text).post()
    }
}
