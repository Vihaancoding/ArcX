import XCTest

/// Favorites belong to a space, clicking one reuses the current tab, and the outline follows the
/// page. Uses `-ArcXScenario favorites`: "Personal" has Alpha, Beta, Gamma (Gamma selected) and
/// the favorites "Fav Alpha" / "Fav Beta"; "Work" has "Fav Gamma".
final class SidebarFavoriteNavigationUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest", "-ArcXScenario", "favorites"]
        app.launch()
        app.activate()
        // The first launch of a test session sometimes has no window yet; retry once.
        if !app.windows.firstMatch.waitForExistence(timeout: 15) {
            app.terminate()
            app.launch()
            app.activate()
            _ = app.windows.firstMatch.waitForExistence(timeout: 15)
        }
    }

    override func tearDownWithError() throws {
        // Always keep the final state and the accessibility tree, to explain a failure.
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "fav final screen"
        screen.lifetime = .keepAlways
        add(screen)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "fav accessibility tree"
        tree.lifetime = .keepAlways
        add(tree)
        app?.terminate()
    }

    func testFavoritesAreSpecificToTheSpaceAndReuseTheCurrentTab() throws {
        let alpha = element("favorite-Fav Alpha")
        let beta = element("favorite-Fav Beta")
        XCTAssertTrue(alpha.waitForExistence(timeout: 20), "Personal shows its favorites")
        XCTAssertTrue(beta.exists)
        XCTAssertFalse(element("favorite-Fav Gamma").exists, "Work's favorite is not shown in Personal")
        XCTAssertEqual(todayTabCount(), 3)
        XCTAssertFalse(isActive(alpha) || isActive(beta), "Gamma is open, which is neither favorite")
        attachScreenshot("fav 1 Personal, no favorite active")

        // Clicking a favorite navigates the selected tab (Gamma): still three tabs.
        beta.click()
        XCTAssertTrue(waitUntil { self.isActive(beta) }, "Fav Beta is outlined once its page is showing")
        XCTAssertFalse(isActive(alpha))
        XCTAssertEqual(todayTabCount(), 3, "Clicking a favorite must not create a Today tab")
        attachScreenshot("fav 2 Fav Beta active")

        // Another favorite moves the outline; still no new tab.
        alpha.click()
        XCTAssertTrue(waitUntil { self.isActive(alpha) })
        XCTAssertTrue(waitUntil { !self.isActive(beta) }, "The outline leaves Fav Beta")
        XCTAssertEqual(todayTabCount(), 3)

        // Switching space swaps the favorites, with no stale outline.
        element("space-Work").click()
        let gamma = element("favorite-Fav Gamma")
        XCTAssertTrue(gamma.waitForExistence(timeout: 5), "Work shows its own favorite")
        XCTAssertTrue(waitUntil { !self.element("favorite-Fav Alpha").exists }, "Personal's favorites disappear")
        XCTAssertFalse(isActive(gamma), "Work has no tab open, so nothing is outlined")
        attachScreenshot("fav 3 Work space favorites")

        element("space-Personal").click()
        XCTAssertTrue(element("favorite-Fav Alpha").waitForExistence(timeout: 5))
        XCTAssertTrue(waitUntil { self.isActive(self.element("favorite-Fav Alpha")) }, "Back in Personal the outline returns")
        XCTAssertFalse(element("favorite-Fav Gamma").exists)
        attachScreenshot("fav 4 Back in Personal")
    }

    /// The sidebar's page must always be the current space's, however the space was reached and
    /// whether or not the sidebar was hidden meanwhile (a stale page once survived this).
    func testSidebarPageAlwaysMatchesTheCurrentSpace() throws {
        XCTAssertTrue(element("favorite-Fav Alpha").waitForExistence(timeout: 20))
        for round in 1...6 {
            app.typeKey("s", modifierFlags: .command)          // hide
            app.typeKey("2", modifierFlags: .control)          // Work, while hidden
            app.typeKey("s", modifierFlags: .command)          // show
            XCTAssertTrue(element("favorite-Fav Gamma").waitForExistence(timeout: 5), "Round \(round): Work's page")
            XCTAssertTrue(waitUntil { !self.element("favorite-Fav Alpha").exists }, "Round \(round): no stale Personal page")

            app.typeKey("1", modifierFlags: .control)          // back to Personal, sidebar visible
            XCTAssertTrue(element("favorite-Fav Alpha").waitForExistence(timeout: 5), "Round \(round): Personal's page")
            XCTAssertTrue(waitUntil { !self.element("favorite-Fav Gamma").exists }, "Round \(round): no stale Work page")
        }
        attachScreenshot("fav 5 after repeated hide, switch, show")
    }

    // MARK: Helpers

    private func isActive(_ favorite: XCUIElement) -> Bool {
        (favorite.value as? String) == "Current page"
    }

    private func todayTabCount() -> Int {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'today-tab-'")).count
    }

    private func waitUntil(timeout: TimeInterval = 10, _ condition: @escaping () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
