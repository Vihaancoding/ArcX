import SwiftUI
import AppKit

/// One page of the first-run tour.
enum OnboardingStep: Int, CaseIterable, Identifiable {
    case welcome, sidebar, commandBar, tabs, spaces, peekAndSplit, privacy, ready

    struct Shortcut: Hashable {
        let keys: String
        let label: String
    }

    var id: Int { rawValue }

    /// SF Symbol for the page. The welcome page shows the app icon instead.
    var symbol: String {
        switch self {
        case .welcome: "hand.wave"
        case .sidebar: "sidebar.left"
        case .commandBar: "magnifyingglass"
        case .tabs: "pin"
        case .spaces: "square.grid.2x2"
        case .peekAndSplit: "rectangle.split.2x1"
        case .privacy: "lock.shield"
        case .ready: "checkmark.circle.fill"
        }
    }

    var title: String {
        switch self {
        case .welcome: "Welcome to ArcX"
        case .sidebar: "Everything is in the sidebar"
        case .commandBar: "Go anywhere with the command bar"
        case .tabs: "Pin what you keep coming back to"
        case .spaces: "Spaces keep your life apart"
        case .peekAndSplit: "Peek and split view"
        case .privacy: "Private by default"
        case .ready: "You're all set"
        }
    }

    var detail: String {
        switch self {
        case .welcome:
            "A calm, native browser for your Mac, built on WebKit. This one-minute tour shows the few things worth knowing."
        case .sidebar:
            "Navigation, the address pill, favorites and your tabs all live on the left. Hide it for a full-width page, then hover the left edge to bring it back."
        case .commandBar:
            "One box finds open tabs, bookmarks, history, Spaces and commands, or searches the web. Start typing and press Return."
        case .tabs:
            "Pinned tabs stay above the divider and remember their page. Tabs you stop using are tidied away into the Archive after 12 hours, and you can get them back."
        case .spaces:
            "A Space is a group of tabs and favorites with its own color. Each Space uses a profile with its own logins and cookies, so work and personal never mix."
        case .peekAndSplit:
            "Open a link in a floating card without leaving your page, or put two pages side by side."
        case .privacy:
            "Known ad and tracker domains are blocked, passwords are saved only in your Keychain, and sites ask before using your camera, microphone or location. There is no Incognito window: use a separate profile instead."
        case .ready:
            "Switching from Arc? You can bring your Spaces, pinned tabs, bookmarks and history across. You can replay this tour any time from the Help menu."
        }
    }

    var shortcuts: [Shortcut] {
        switch self {
        case .welcome: []
        case .sidebar:
            [Shortcut(keys: "⌘S", label: "Hide or show the sidebar"),
             Shortcut(keys: "⌘L", label: "Jump to the address pill")]
        case .commandBar:
            [Shortcut(keys: "⌘T", label: "New tab and command bar"),
             Shortcut(keys: "⌘K", label: "Command bar, from anywhere")]
        case .tabs:
            [Shortcut(keys: "⌘D", label: "Pin or unpin this tab"),
             Shortcut(keys: "⌘W", label: "Close tab"),
             Shortcut(keys: "⇧⌘T", label: "Reopen the last closed tab")]
        case .spaces:
            [Shortcut(keys: "⌃1…9", label: "Go to a Space"),
             Shortcut(keys: "⌘⇧P", label: "Pick a Space"),
             Shortcut(keys: "Swipe", label: "Two fingers over the sidebar")]
        case .peekAndSplit:
            [Shortcut(keys: "⇧-click", label: "Peek at a link"),
             Shortcut(keys: "⌘O", label: "Keep a Peek as a tab"),
             Shortcut(keys: "⌃⇧=", label: "Split view")]
        case .privacy:
            [Shortcut(keys: "⌘,", label: "Open Settings"),
             Shortcut(keys: "⌘Y", label: "History and bookmarks")]
        case .ready:
            []
        }
    }
}

/// Whether the first-run tour has been finished or skipped. The defaults are injectable so tests
/// never touch the real preferences.
struct OnboardingProgress {
    static let completedKey = "onboardingCompleted"

    let defaults: UserDefaults

    var isCompleted: Bool { defaults.bool(forKey: Self.completedKey) }

    func markCompleted() { defaults.set(true, forKey: Self.completedKey) }

    func reset() { defaults.removeObject(forKey: Self.completedKey) }
}

/// The first-run tour: a card over the browser with one short page per idea.
struct OnboardingView: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow
    @State private var step = OnboardingStep.welcome

    private var isFirst: Bool { step == OnboardingStep.allCases.first }
    private var isLast: Bool { step == OnboardingStep.allCases.last }

    var body: some View {
        ZStack {
            // Swallows clicks so the page behind the tour can't be used by accident.
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {}
            card
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding")
        .onExitCommand { finish() }
    }

    private var card: some View {
        VStack(spacing: DS.Spacing.lg) {
            VStack(spacing: DS.Spacing.md) {
                artwork
                VStack(spacing: DS.Spacing.xs) {
                    Text(step.title)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(DS.Palette.textPrimary)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("onboarding-title")
                    Text(step.detail)
                        .font(.system(size: 14))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !step.shortcuts.isEmpty {
                    VStack(spacing: DS.Spacing.xs) {
                        ForEach(step.shortcuts, id: \.self) { shortcut in
                            shortcutRow(shortcut)
                        }
                    }
                    .padding(.top, DS.Spacing.xxs)
                }
            }
            .id(step)
            .transition(.opacity)

            Spacer(minLength: 0)

            pageDots

            buttons
        }
        .padding(DS.Spacing.xl)
        .frame(width: 460)
        .frame(minHeight: 380)
        .fixedSize(horizontal: false, vertical: true)
        .background(DS.Palette.floating,
                    in: RoundedRectangle(cornerRadius: DS.Radius.floating, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.floating, style: .continuous)
                .strokeBorder(DS.Palette.floatingEdge, lineWidth: DS.Border.hairline)
        )
        .shadow(color: DS.Palette.shadow, radius: 28, y: 8)
    }

    @ViewBuilder
    private var artwork: some View {
        if step == .welcome {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
        } else {
            Image(systemName: step.symbol)
                .font(.system(size: 30, weight: .regular))
                .foregroundStyle(.tint)
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
        }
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
        .frame(maxWidth: 320)
    }

    private var pageDots: some View {
        HStack(spacing: DS.Spacing.xs) {
            ForEach(OnboardingStep.allCases) { page in
                Circle()
                    .fill(page == step ? DS.Palette.textPrimary : DS.Palette.textTertiary.opacity(0.4))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
    }

    private var buttons: some View {
        HStack {
            if isLast {
                Button("Import from Arc…") {
                    openWindow(id: "arc-import")
                    finish()
                }
                .accessibilityIdentifier("onboarding-import")
            } else {
                Button("Skip Tour") { finish() }
                    .accessibilityIdentifier("onboarding-skip")
            }
            Spacer()
            if !isFirst {
                Button("Back") { go(-1) }
                    .accessibilityIdentifier("onboarding-back")
            }
            Button(isLast ? "Start Browsing" : (isFirst ? "Take the Tour" : "Next")) {
                if isLast { finish() } else { go(1) }
            }
            .keyboardShortcut(.defaultAction)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("onboarding-next")
        }
    }

    private func go(_ delta: Int) {
        let all = OnboardingStep.allCases
        guard let next = all.first(where: { $0.rawValue == step.rawValue + delta }) else { return }
        withAnimation(DS.Motion.standard) { step = next }
    }

    private func finish() {
        withAnimation(DS.Motion.surface) { state.finishOnboarding() }
    }
}
