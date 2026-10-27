import XCTest

/// Screenshots of the stress scenario at different window sizes and states, published by CI so
/// the layout can be reviewed. Most steps are best-effort (they attach what they find); the
/// asserts cover what must never be unreachable: the Library (and with it the archive) and the
/// space controls, at the minimum window size, docked or collapsed.
final class VisualAuditUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(size: String, scenario: String = "stress", dark: Bool = false) {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest", "-ArcXScenario", scenario, "-ArcXWindow", size]
        if dark { app.launchArguments += ["-ArcXDark"] }
        app.launch()
        app.activate()
        // The app resizes its window shortly after launch; let layout, favicons and tabs settle.
        _ = element("space-Personal").waitForExistence(timeout: 20)
        pause(4)
        // Park the pointer over the page, so no tooltip or window-zoom popover gets captured.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)).hover()
        pause(1)
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    // MARK: Window sizes

    func testNormalWindow() {
        launch(size: "1280x800")
        shot("10 stress 1280x800 sidebar docked")
        assertControlsReachable()
        openLibrary(section: "Archive")
        shotScreen("12 stress Library popover, archive")
    }

    func testMinimumWindow() {
        launch(size: "760x480")
        shot("20 stress 760x480 minimum")
        assertControlsReachable()
        openLibrary(section: "Archive")
        shotScreen("21 stress 760x480 Library archive")
    }

    func testMediumWindow() {
        launch(size: "900x700")
        shot("30 stress 900x700")
        assertControlsReachable()
    }

    func testLargeWindow() {
        launch(size: "2200x1300")
        shot("40 stress large window")
    }

    func testDarkAppearance() {
        launch(size: "1280x800", dark: true)
        shot("50 stress dark 1280x800")
    }

    func testDefaultScenario() {
        launch(size: "1100x760", scenario: "default")
        shot("60 default seed")
    }

    func testFavoritesScenarioLaunches() {
        launch(size: "1100x760", scenario: "favorites")
        shot("97 favorites scenario")
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "97 favorites scenario tree"
        tree.lifetime = .keepAlways
        add(tree)
    }

    // MARK: States

    func testSidebarCollapsed() {
        launch(size: "1280x800")
        app.typeKey("s", modifierFlags: .command)
        pause(1.5)
        shot("70 stress sidebar collapsed")
        revealSidebarOverlay()
        shot("70b stress sidebar revealed from the left edge")
        let library = element("library-button")
        XCTAssertTrue(library.exists, "Library must stay reachable with the sidebar hidden")
        XCTAssertTrue(library.isHittable, "…and not be clipped")
        openLibrary(section: "Archive")
        shotScreen("71 collapsed Library archive")
    }

    func testSidebarCollapsedMinimumWindow() {
        launch(size: "760x480")
        app.typeKey("s", modifierFlags: .command)
        pause(1.5)
        shot("72 stress collapsed 760x480")
        revealSidebarOverlay()
        shot("72b stress collapsed 760x480, sidebar revealed")
        XCTAssertTrue(element("library-button").isHittable, "Library reachable in a collapsed minimum-size window")
    }

    func testCommandBar() {
        launch(size: "1280x800")
        app.typeKey("k", modifierFlags: .command)
        pause(1)
        shot("80 command bar, empty")
        app.typeText("tab")
        pause(1)
        shot("81 command bar, query")
    }

    func testSplitView() {
        launch(size: "1280x800")
        app.typeKey("=", modifierFlags: [.control, .shift])
        pause(2)
        shot("90 split view")
    }

    func testFullScreen() {
        launch(size: "1280x800")
        let green = app.windows.firstMatch.buttons[XCUIIdentifierFullScreenWindow]
        if green.exists { green.click() } else { app.typeKey("f", modifierFlags: [.command, .control]) }
        pause(5)
        shotScreen("95 fullscreen")
        assertControlsReachable()
        if green.exists { green.click() } else { app.typeKey("f", modifierFlags: [.command, .control]) }
        pause(2)
    }

    func testOtherSpaces() {
        launch(size: "1280x800")
        element("space-School").click()
        pause(1.5)
        shot("96 School space")
    }

    // MARK: Helpers

    private func assertControlsReachable() {
        for id in ["library-button", "space-Personal"] {
            let item = element(id)
            XCTAssertTrue(item.exists, "\(id) should exist")
            XCTAssertTrue(item.isHittable, "\(id) should be on screen and not clipped")
        }
    }

    /// With the sidebar hidden, it slides out over the page when the pointer reaches the left edge.
    private func revealSidebarOverlay() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 3, dy: 0)).hover()
        pause(1.5)
    }

    private func openLibrary(section: String) {
        let button = element("library-button")
        guard button.exists else { return }
        button.click()
        pause(1)
        let tab = app.radioButtons[section]
        if tab.exists { tab.click() } else if app.buttons[section].exists { app.buttons[section].click() }
        pause(1)
    }

    private func pause(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func shot(_ name: String) {
        attach(app.windows.firstMatch.screenshot(), name)
    }

    /// Whole screen, for popovers and full screen, which are not part of the main window.
    private func shotScreen(_ name: String) {
        attach(XCUIScreen.main.screenshot(), name)
    }

    private func attach(_ screenshot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
