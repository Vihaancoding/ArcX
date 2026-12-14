import Foundation

extension BrowserState {
    /// Shows the tour the first time ArcX opens. UI tests never see it, so their layouts stay unchanged.
    func showOnboardingIfFirstRun() {
        guard !UITestSupport.isActive, !onboardingProgress.isCompleted else { return }
        onboardingVisible = true
    }

    /// Opens the tour again, from the Help menu or the command bar.
    func showOnboarding() {
        onboardingVisible = true
    }

    /// Closes the tour, whether it was finished or skipped, and remembers that it was seen.
    func finishOnboarding() {
        onboardingVisible = false
        onboardingProgress.markCompleted()
    }
}
