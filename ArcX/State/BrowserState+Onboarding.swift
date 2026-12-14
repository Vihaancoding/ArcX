import Foundation
import Combine

extension BrowserState {
    /// Shows the tour when ArcX opens on a brand-new install. UI tests never see it, so their
    /// layouts stay unchanged.
    func showOnboardingIfFirstRun() {
        showOnboardingIfFirstRun(isNewInstall: isNewInstall, uiTesting: UITestSupport.isActive)
    }

    /// The launch decision, with its inputs spelled out so tests can drive it.
    ///
    /// - A finished or skipped tour never shows again on its own (Help › Welcome Tour replays it).
    /// - An install that already had saved data before this launch is an update from a version
    ///   without the tour: it is marked as seen without showing anything.
    /// - The step within the tour is not saved. Quitting mid-tour replays it from the start on the
    ///   next launch, but only if it was never finished or skipped; a tour that was started on this
    ///   Mac counts as this install's own first run even though a session file now exists.
    func showOnboardingIfFirstRun(isNewInstall: Bool, uiTesting: Bool) {
        guard !uiTesting, !onboardingProgress.isCompleted else { return }
        guard isNewInstall || onboardingProgress.hasStarted else {
            onboardingProgress.markCompleted(.existingInstall)
            return
        }
        onboardingVisible = true
    }

    /// Opens the tour again, from the Help menu or the command bar.
    func showOnboarding() {
        onboardingVisible = true
    }

    /// Closes the tour and remembers, on this Mac only, that it was seen and how it ended.
    func finishOnboarding(_ outcome: OnboardingProgress.Outcome = .finished) {
        onboardingVisible = false
        onboardingProgress.markCompleted(outcome)
    }

    /// IDs of the pinned tabs in every Space.
    var pinnedTabIDs: Set<UUID> {
        Set(spaces.flatMap { space in space.pinnedTabs.map(\.id) })
    }

    /// Fires whenever a Space's pinned tabs change, or Spaces are added or removed. `@Published`
    /// sends before the new value is stored, so read `pinnedTabIDs` on a later turn of the main
    /// actor (an `async` loop over `.values` does).
    var pinnedTabsChanged: AnyPublisher<Void, Never> {
        $spaces
            .map { spaces in
                Publishers.MergeMany(spaces.map { space in space.$pinnedTabs.map { _ in () } })
            }
            .switchToLatest()
            .eraseToAnyPublisher()
    }
}
