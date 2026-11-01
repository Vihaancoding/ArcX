import XCTest

/// Drives the real app through the Morning Briefing, quick capture, notes and the developer tools.
final class WorkspaceFlowUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(scenario: String = "briefing", extra: [String] = []) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest", "-ArcXScenario", scenario, "-ArcXWindow", "1280x800"] + extra
        app.launch()
        app.activate()
        XCTAssertTrue(element("space-Personal").waitForExistence(timeout: 20))
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    func testBriefingOpensShowsRealDataAndEscapeClosesIt() {
        launch()
        app.typeKey("b", modifierFlags: [.command, .shift])
        let briefing = element("briefing")
        XCTAssertTrue(briefing.waitForExistence(timeout: 10), "⇧⌘B opens the Morning Briefing")
        XCTAssertTrue(app.staticTexts["Finish the quarterly report"].waitForExistence(timeout: 5), "priorities come from the store")
        attach("w1 briefing top")
        XCTAssertTrue(textExists("A tour of Swift concurrency"), "reading queue")
        XCTAssertTrue(textExists("Sample headline one"), "cached feed items")
        XCTAssertTrue(textExists("Compare this with the draft from Monday."), "a note on an open page")
        XCTAssertTrue(element("attention-dupes").waitForExistence(timeout: 8), "the duplicate is real")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(waitForGone(briefing), "Esc closes it")
    }

    func testPriorityCanBeAddedAndCompletedFromTheBriefing() {
        launch()
        app.typeKey("b", modifierFlags: [.command, .shift])
        XCTAssertTrue(element("briefing").waitForExistence(timeout: 10))
        // Two priorities exist, so one more fits.
        let field = element("briefing-priority-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        reveal(field)
        field.click()
        field.typeText("Ship the briefing\n")
        XCTAssertTrue(textExists("Ship the briefing"))
        XCTAssertFalse(element("briefing-priority-field").exists, "three open priorities: the add field gives way")
        app.buttons["Mark done: Ship the briefing"].click()
        XCTAssertTrue(waitForGone(app.buttons["Mark done: Ship the briefing"]), "a finished priority leaves the list")
    }

    func testQuickCaptureFromTheCommandBarLandsInTheBriefing() {
        launch()
        app.typeKey("t", modifierFlags: .command)
        let field = element("command-bar-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("+ call the dentist")
        attach("w2 quick capture rows")
        app.typeKey(.return, modifierFlags: [])      // first row: Priority
        XCTAssertTrue(element("notice-toast").waitForExistence(timeout: 5), "capture confirms in one line")
        app.typeKey("b", modifierFlags: [.command, .shift])
        XCTAssertTrue(textExists("call the dentist"), "the captured priority is in the briefing")
    }

    func testStartingFocusFromTheBriefingShowsItInTheStatusStrip() {
        launch()
        app.typeKey("b", modifierFlags: [.command, .shift])
        XCTAssertTrue(element("briefing").waitForExistence(timeout: 10))
        reveal(element("briefing-start-focus"))
        element("briefing-start-focus").click()
        XCTAssertTrue(app.buttons["END FOCUS"].waitForExistence(timeout: 8), "the briefing now offers End Focus")
        XCTAssertTrue(element("focus-pill").waitForExistence(timeout: 8), "the sidebar shows Focus as active")
        attach("w3 briefing with focus running")
    }

    func testTabSearchFindsTabsInEverySpace() {
        launch()
        app.typeKey("a", modifierFlags: [.command, .shift])
        let field = element("command-bar-field")
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("essay")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Essay draft'")).firstMatch.waitForExistence(timeout: 5),
                      "a tab from the other Space is found")
        attach("w4 tab search")
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(element("today-tab-Essay draft").waitForExistence(timeout: 8), "Return jumps to its Space and tab")
    }

    func testNoteCanBeWrittenAndReadBackInTheBriefing() {
        launch()
        app.menuBars.menuBarItems["Tools"].click()
        app.menuBars.menuItems["Add Note to This Page…"].click()
        let editor = element("note-editor")
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "the note sheet opens")
        editor.click()
        editor.typeText("Check the figures")
        attach("w5 note sheet")
        element("note-save").click()
        app.typeKey("b", modifierFlags: [.command, .shift])
        XCTAssertTrue(textExists("Check the figures"))
    }

    func testDeveloperPanelNavigationLogViewportAndConsole() {
        launch()
        // Navigation diagnostics.
        app.typeKey("l", modifierFlags: [.command, .option])
        XCTAssertTrue(element("developer-panel").waitForExistence(timeout: 5), "⌥⌘L opens the developer panel")
        app.typeKey("r", modifierFlags: .command)                 // reload the page to generate events
        let found = element("nav-FINISH").waitForExistence(timeout: 15)
        attach("w6 navigation diagnostics")
        XCTAssertTrue(found, "the log shows the navigation finishing")

        // Viewport.
        app.typeKey("v", modifierFlags: [.command, .option])
        let phone = element("viewport-393")
        XCTAssertTrue(phone.waitForExistence(timeout: 5))
        phone.click()
        XCTAssertTrue(element("viewport-size-badge").waitForExistence(timeout: 5), "the viewport badge shows the size")
        XCTAssertTrue(textExists("393 × 852"), "the badge names the size")
        attach("w7 viewport phone")
        element("viewport-reset").click()
        XCTAssertTrue(waitForGone(element("viewport-size-badge")), "reset returns to normal sizing")

        // Console.
        app.typeKey("j", modifierFlags: [.command, .option])
        let input = element("console-input")
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        input.click()
        input.typeText("document.title.length + 1")
        app.typeKey(.return, modifierFlags: .command)
        let result = app.staticTexts.matching(NSPredicate(format: "label MATCHES '[0-9]+'")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 8), "the console prints the result")
        attach("w8 console")
    }

    // MARK: Helpers

    /// Text that may be a plain label or part of a tappable row.
    private func textExists(_ text: String, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        while Date() < deadline {
            if app.staticTexts.matching(predicate).firstMatch.exists || app.buttons.matching(predicate).firstMatch.exists
                || app.otherElements.matching(predicate).firstMatch.exists { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        return false
    }

    /// Scrolls the briefing until `target` can be clicked.
    private func reveal(_ target: XCUIElement) {
        for _ in 0..<8 where !target.isHittable {
            element("briefing").scroll(byDeltaX: 0, deltaY: -300)
        }
    }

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
