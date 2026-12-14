import XCTest
@testable import ArcX

/// The first-run tour: every page has copy, it is remembered once seen, and it can be replayed.
@MainActor
final class OnboardingTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "local.arcx.tests.onboarding"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    func testEveryStepHasCopy() {
        for step in OnboardingStep.allCases {
            XCTAssertFalse(step.title.isEmpty, "\(step) has no title")
            XCTAssertFalse(step.detail.isEmpty, "\(step) has no text")
            XCTAssertFalse(step.symbol.isEmpty, "\(step) has no symbol")
        }
    }

    func testTourStartsWithWelcomeAndEndsReady() {
        XCTAssertEqual(OnboardingStep.allCases.first, .welcome)
        XCTAssertEqual(OnboardingStep.allCases.last, .ready)
    }

    func testProgressIsRememberedAndResettable() {
        let progress = OnboardingProgress(defaults: makeDefaults())
        XCTAssertFalse(progress.isCompleted)
        progress.markCompleted()
        XCTAssertTrue(progress.isCompleted)
        progress.reset()
        XCTAssertFalse(progress.isCompleted)
    }

    func testReplayShowsTheTourAgain() {
        let profileID = UUID()
        let space = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: "house.fill",
                                profileID: profileID, pinned: [], tabs: [], favorites: [])
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: profileID, name: "Default")],
                                    spaces: [space], selectedSpaceID: space.id,
                                    favorites: [], sidebarVisible: true)
        let state = BrowserState(session: session)
        state.onboardingProgress = OnboardingProgress(defaults: makeDefaults())
        state.finishOnboarding()
        XCTAssertTrue(state.onboardingProgress.isCompleted)
        XCTAssertFalse(state.onboardingVisible)
        state.showOnboarding()
        XCTAssertTrue(state.onboardingVisible)
        state.finishOnboarding()
        XCTAssertFalse(state.onboardingVisible)
    }
}
