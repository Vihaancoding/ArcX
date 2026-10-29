import XCTest

/// Favorites belong to a space. The `-ArcXUITest` session seeds "Personal" (Today: Alpha, Beta,
/// Gamma · favorite: Example) and an empty "Work" space with no favorites.
final class SpaceFavoritesUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest"]
        app.launch()
        app.activate()
    }

    override func tearDownWithError() throws {
        // The final state, whatever happened: a failed step is then easy to explain.
        let screen = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screen.name = "space favorites final screen"
        screen.lifetime = .keepAlways
        add(screen)
        let tree = XCTAttachment(string: app.debugDescription)
        tree.name = "space favorites final tree"
        tree.lifetime = .keepAlways
        add(tree)
        app?.terminate()
    }

    func testFavoritesSwitchWithTheSpace() throws {
        let example = element("favorite-Example")
        XCTAssertTrue(example.waitForExistence(timeout: 20), "Personal's seeded favorite should show")

        // 1. Add a second favorite to Personal by dragging a tab into the grid.
        drag(element("today-tab-Beta"), to: element("favorites-grid"))
        XCTAssertTrue(element("favorite-Beta").waitForExistence(timeout: 5), "Beta should become a Personal favorite")
        attachScreenshot("1 Personal favorites")

        // 2. Work has none of Personal's favorites.
        element("space-Work").click()
        XCTAssertTrue(waitForNonExistence(of: element("favorite-Example"), timeout: 5), "Example must leave with Personal")
        XCTAssertFalse(element("favorite-Beta").exists, "Beta must leave with Personal")
        XCTAssertFalse(element("favorites-grid").exists, "Work has no favorites, so no grid")
        attachScreenshot("2 Work has no favorites")

        // 3. Back in Personal, exactly its favorites return.
        element("space-Personal").click()
        XCTAssertTrue(element("favorite-Example").waitForExistence(timeout: 5))
        XCTAssertTrue(element("favorite-Beta").exists)

        // 4. Removing one in Personal leaves the other.
        let beta = element("favorite-Beta")
        waitUntilSettled(beta)
        beta.rightClick()
        let remove = app.menuItems["Remove from Favorites"]
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        remove.click()
        XCTAssertTrue(waitForNonExistence(of: element("favorite-Beta"), timeout: 5))
        XCTAssertTrue(element("favorite-Example").exists)

        // 5. Collapse the sidebar, switch spaces while it is hidden, expand it: no stale grid.
        app.typeKey("s", modifierFlags: .command)
        app.typeKey("2", modifierFlags: .control)
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(element("space-Work").waitForExistence(timeout: 5))
        XCTAssertTrue(waitForNonExistence(of: element("favorite-Example"), timeout: 5),
                      "After collapsing and expanding the sidebar, Work still shows no favorites")
        attachScreenshot("3 Work after collapsing and expanding the sidebar")

        app.typeKey("1", modifierFlags: .control)
        XCTAssertTrue(element("favorite-Example").waitForExistence(timeout: 5), "Personal's favorite comes back")
        attachScreenshot("4 Personal again")
    }

    // MARK: Helpers

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func drag(_ source: XCUIElement, to target: XCUIElement) {
        XCTAssertTrue(source.waitForExistence(timeout: 5), "Missing drag source \(source)")
        XCTAssertTrue(target.waitForExistence(timeout: 5), "Missing drop target \(target)")
        waitUntilSettled(source)
        waitUntilSettled(target)
        source.click(forDuration: 0.6, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    /// Waits until the element's frame stops changing (animations finished), up to 3 s.
    private func waitUntilSettled(_ element: XCUIElement) {
        var last = element.frame
        var stableReads = 0
        let deadline = Date().addingTimeInterval(3)
        while stableReads < 3 && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            let frame = element.frame
            stableReads = frame == last ? stableReads + 1 : 0
            last = frame
        }
    }

    private func waitForNonExistence(of element: XCUIElement, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
