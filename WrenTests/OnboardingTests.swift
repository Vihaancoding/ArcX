import XCTest
@testable import Wren

/// The Welcome Tour: short first-run path, opt-in extras, shown only to new installs, outcome kept
/// on this Mac, and replayable. Uses throwaway defaults and an in-memory session only.
@MainActor
final class OnboardingTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let name = "local.wren.tests.onboarding"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// A state built from an in-memory session (never the session on disk), with throwaway progress.
    private func makeState() -> BrowserState {
        let profileID = UUID()
        let space = SpaceRecord(id: UUID(), name: "Personal", colorHex: Space.palette[0], icon: "house.fill",
                                profileID: profileID, pinned: [], tabs: [], favorites: [])
        let session = SessionRecord(version: SessionRecord.currentVersion,
                                    profiles: [ProfileRecord(id: profileID, name: "Default")],
                                    spaces: [space], selectedSpaceID: space.id,
                                    favorites: [], sidebarVisible: true)
        let state = BrowserState(session: session)
        state.onboardingProgress = OnboardingProgress(defaults: makeDefaults())
        return state
    }

    func testEveryStepHasCopy() {
        for step in OnboardingStep.allCases {
            XCTAssertFalse(step.title.isEmpty, "\(step) has no title")
            XCTAssertFalse(step.lead.isEmpty, "\(step) has no lead sentence")
            XCTAssertLessThanOrEqual(step.lead.count, 100, "\(step) leads with more than one short sentence")
            XCTAssertFalse(step.symbol.isEmpty, "\(step) has no symbol")
            for shortcut in step.shortcuts {
                XCTAssertFalse(shortcut.spoken.isEmpty, "\(shortcut.keys) has no spoken label")
                XCTAssertFalse(shortcut.identifier.isEmpty)
            }
        }
    }

    func testFirstRunPathIsShortAndHasTryItSteps() {
        let steps = OnboardingPath.newUser.steps
        XCTAssertEqual(steps.first, .welcome)
        XCTAssertEqual(steps.last, .ready)
        XCTAssertLessThanOrEqual(steps.count, 5, "welcome plus at most four pages")
        XCTAssertEqual(steps.compactMap(\.tryIt), [.openCommandBar, .pinTab, .summarise])
        XCTAssertTrue(steps.contains(.summarise), "the AI feature is on the first-run path")
    }

    func testArcPathGoesStraightToImport() {
        XCTAssertEqual(OnboardingPath.arc.steps, [.welcome, .importArc, .ready])
    }

    func testAdvancedPagesAreOnlyInMoreTips() {
        let tips: [OnboardingStep] = [.spaces, .peekAndSplit, .research, .briefing, .privacy]
        for step in tips {
            XCTAssertTrue(OnboardingPath.tips.steps.contains(step))
            XCTAssertFalse(OnboardingPath.newUser.steps.contains(step))
            XCTAssertFalse(OnboardingPath.arc.steps.contains(step))
        }
        // Every page is reachable from some path.
        let reachable = Set(OnboardingPath.newUser.steps + OnboardingPath.arc.steps + OnboardingPath.tips.steps)
        XCTAssertEqual(reachable, Set(OnboardingStep.allCases))
    }

    func testPeekShortcutSaysItNeedsAPeek() {
        let keep = OnboardingStep.peekAndSplit.shortcuts.first { $0.keys == "⌘O" }
        XCTAssertNotNil(keep)
        XCTAssertTrue(keep?.label.contains("while a Peek is open") ?? false)
    }

    func testProgressIsRememberedAndResettable() {
        let progress = OnboardingProgress(defaults: makeDefaults())
        XCTAssertFalse(progress.isCompleted)
        XCTAssertFalse(progress.hasStarted)
        XCTAssertNil(progress.outcome)
        progress.recordStep(.pinTab)
        XCTAssertEqual(progress.lastStep, .pinTab)
        XCTAssertTrue(progress.hasStarted)
        progress.markCompleted(.escaped)
        XCTAssertTrue(progress.isCompleted)
        XCTAssertEqual(progress.outcome, .escaped)
        progress.reset()
        XCTAssertFalse(progress.isCompleted)
        XCTAssertNil(progress.lastStep)
        XCTAssertNil(progress.outcome)
    }

    func testEveryOutcomeIsRecorded() {
        let state = makeState()
        for outcome in OnboardingProgress.Outcome.allCases {
            state.showOnboarding()
            state.finishOnboarding(outcome)
            XCTAssertFalse(state.onboardingVisible)
            XCTAssertEqual(state.onboardingProgress.outcome, outcome)
        }
    }

    func testNewInstallSeesTheTour() {
        let state = makeState()
        state.showOnboardingIfFirstRun(isNewInstall: true, uiTesting: false)
        XCTAssertTrue(state.onboardingVisible)
        XCTAssertFalse(state.onboardingProgress.isCompleted)
    }

    func testExistingInstallIsMarkedSeenSilently() {
        let state = makeState()
        state.showOnboardingIfFirstRun(isNewInstall: false, uiTesting: false)
        XCTAssertFalse(state.onboardingVisible)
        XCTAssertTrue(state.onboardingProgress.isCompleted)
        XCTAssertEqual(state.onboardingProgress.outcome, .existingInstall)
    }

    func testStateFromAGivenSessionIsNotANewInstall() {
        let state = makeState()
        XCTAssertFalse(state.isNewInstall)
        state.showOnboardingIfFirstRun()
        XCTAssertFalse(state.onboardingVisible)
    }

    func testUITestsNeverSeeTheTour() {
        let state = makeState()
        state.showOnboardingIfFirstRun(isNewInstall: true, uiTesting: true)
        XCTAssertFalse(state.onboardingVisible)
        XCTAssertFalse(state.onboardingProgress.isCompleted, "UI tests leave the progress alone")
    }

    func testTourQuitMidwayReplaysOnNextLaunch() {
        let state = makeState()
        // Started on an earlier launch, never finished; the session file exists by now.
        state.onboardingProgress.recordStep(.commandBar)
        state.showOnboardingIfFirstRun(isNewInstall: false, uiTesting: false)
        XCTAssertTrue(state.onboardingVisible)
    }

    func testFinishedTourDoesNotShowOnLaunchAgain() {
        let state = makeState()
        state.onboardingProgress.recordStep(.welcome)
        state.finishOnboarding(.skipped)
        state.showOnboardingIfFirstRun(isNewInstall: true, uiTesting: false)
        XCTAssertFalse(state.onboardingVisible)
    }

    func testReplayShowsTheTourAgain() {
        let state = makeState()
        state.finishOnboarding()
        XCTAssertTrue(state.onboardingProgress.isCompleted)
        XCTAssertFalse(state.onboardingVisible)
        state.showOnboarding()
        XCTAssertTrue(state.onboardingVisible)
        state.finishOnboarding(.finished)
        XCTAssertFalse(state.onboardingVisible)
        XCTAssertEqual(state.onboardingProgress.outcome, .finished)
    }
}
