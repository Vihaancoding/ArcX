import XCTest

/// Drives the real UI for the things that must work end to end: ⌘T, Tidy/Clear → Archive, Focus.
final class UserFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(scenario: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest", "-ArcXScenario", scenario, "-ArcXWindow", "1280x800"]
        app.launch()
        app.activate()
        XCTAssertTrue(element("space-Personal").waitForExistence(timeout: 20))
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    func testCommandTTogglesTheBarRepeatedlyAndEscapeClosesIt() {
        launch(scenario: "stress")
        let field = element("command-bar-field")
        for round in 1...3 {
            app.typeKey("t", modifierFlags: .command)
            XCTAssertTrue(field.waitForExistence(timeout: 5), "Round \(round): ⌘T opens the bar")
            app.typeKey("t", modifierFlags: .command)
            XCTAssertTrue(waitForGone(field), "Round \(round): ⌘T closes it again")
        }
        // With the page holding the keyboard focus.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).click()
        app.typeKey("t", modifierFlags: .command)
        XCTAssertTrue(field.waitForExistence(timeout: 5), "⌘T opens the bar from the page")
        app.typeText("example")
        XCTAssertEqual(field.value as? String, "example", "typing goes into the bar")
        attach("t1 command bar open from the page")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForGone(field), "Esc closes the bar")
    }

    func testTidyShowsFeedbackAndClearMovesTabsIntoTheArchive() {
        launch(scenario: "stress")
        app.typeKey("2", modifierFlags: .control)               // School: two tabs
        XCTAssertTrue(element("today-tab-Essay draft").waitForExistence(timeout: 10))

        let tidy = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Tidy'")).firstMatch
        XCTAssertTrue(tidy.waitForExistence(timeout: 5))
        tidy.click()
        XCTAssertTrue(element("tidy-feedback").waitForExistence(timeout: 5), "Tidy says what it did")
        attach("t2 tidy feedback")

        let clear = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Clear'")).firstMatch
        clear.click()
        XCTAssertTrue(waitForGone(element("today-tab-Essay draft")), "Clear closes the open tabs")

        element("library-button").click()
        let archive = app.radioButtons["Archive"].exists ? app.radioButtons["Archive"] : app.buttons["Archive"]
        if archive.waitForExistence(timeout: 5) { archive.click() }
        let entry = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS 'Essay draft' OR value CONTAINS 'Essay draft' OR title CONTAINS 'Essay draft'")).firstMatch
        attach("t3 archive after clear")
        XCTAssertTrue(entry.waitForExistence(timeout: 5), "the cleared tab is in the Archive")
    }

    func testFocusInterruptionAppearsAndEndFocusRestoresThePage() {
        launch(scenario: "focus")
        XCTAssertTrue(element("focus-pill").waitForExistence(timeout: 10), "Focus shows as active in the sidebar")
        XCTAssertTrue(element("interruption-screen").waitForExistence(timeout: 10), "the listed site is replaced")
        attach("t4 focus interruption")
        app.buttons["End Focus"].firstMatch.click()
        XCTAssertTrue(waitForGone(element("interruption-screen")))
        XCTAssertTrue(waitForGone(element("focus-pill")))
        attach("t5 after ending focus")
    }

    // MARK: Helpers

    private func waitForGone(_ element: XCUIElement, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !element.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return !element.exists
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
