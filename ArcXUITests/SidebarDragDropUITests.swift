import XCTest

/// Drives the sidebar's drag and drop with real mouse drags. The app is launched with
/// `-ArcXUITest`, which seeds "Personal" (Today: Alpha, Beta, Gamma · favorite: Example) and
/// "Work", and keeps everything in a temporary directory.
final class SidebarDragDropUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest"]
        app.launch()
        app.activate()
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    func testDragTabsIntoPinnedFavoritesAndAnotherSpace() throws {
        let alpha = element("today-tab-Alpha")
        XCTAssertTrue(alpha.waitForExistence(timeout: 20), "Seeded Today tab Alpha should be in the sidebar")
        attachScreenshot("0 Initial sidebar")

        // 1. Today → Pinned
        drag(alpha, to: element("pinned-drop-zone"))
        let pinnedAlpha = element("pinned-tab-Alpha").waitForExistence(timeout: 5)
        attachScreenshot("1 Alpha dragged into Pinned")
        print("DROP-LOG after step 1: \(dropLog())")
        XCTAssertTrue(pinnedAlpha, "Alpha should be pinned")
        XCTAssertFalse(element("today-tab-Alpha").exists, "Alpha should have left Today")

        // 2. Today → Favorites (the tab stays open)
        drag(element("today-tab-Beta"), to: element("favorites-grid"))
        let favoriteBeta = element("favorite-Beta").waitForExistence(timeout: 5)
        attachScreenshot("2 Beta dragged into Favorites")
        XCTAssertTrue(favoriteBeta, "Beta should be a favorite. Drop log: \(dropLog())")
        XCTAssertTrue(element("today-tab-Beta").exists, "Beta should stay open as a tab")

        // 3. Today → another space
        let work = element("space-Work")
        XCTAssertTrue(work.waitForExistence(timeout: 5))
        drag(element("today-tab-Gamma"), to: work)
        let gammaLeft = waitForNonExistence(of: element("today-tab-Gamma"), timeout: 5)
        attachScreenshot("3 Gamma dragged onto the Work space")
        XCTAssertTrue(gammaLeft, "Gamma should have left Personal")

        work.click()
        XCTAssertTrue(element("today-tab-Gamma").waitForExistence(timeout: 5), "Gamma should be in Work's Today list")
        attachScreenshot("4 Work space with Gamma")

        // 4. Pinned tabs can be closed, and ⇧⌘T brings them back pinned.
        element("space-Personal").click()
        let pinnedAlphaRow = element("pinned-tab-Alpha")
        XCTAssertTrue(pinnedAlphaRow.waitForExistence(timeout: 5))
        waitUntilSettled(pinnedAlphaRow)
        pinnedAlphaRow.rightClick()
        let close = app.menuItems.matching(NSPredicate(format: "title == 'Close Tab'"))
            .allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(close, "Pinned tab context menu should offer Close Tab")
        close?.click()
        let alphaClosed = waitForNonExistence(of: element("pinned-tab-Alpha"), timeout: 5)
        attachScreenshot("4b Pinned Alpha closed")
        XCTAssertTrue(alphaClosed, "Closing a pinned tab should remove it")
        app.typeKey("t", modifierFlags: [.command, .shift])
        XCTAssertTrue(element("pinned-tab-Alpha").waitForExistence(timeout: 5), "⇧⌘T should restore Alpha to Pinned")

        // 5. Drop zone visuals. A drag that ends outside any drop target leaves the zones up
        //    until the next click, which lets the screenshot show them.
        element("space-Personal").click()
        XCTAssertTrue(element("pinned-tab-Alpha").waitForExistence(timeout: 5))
        cancelledDrag(element("today-tab-Beta"))
        attachScreenshot("5 Favorites drop outline during a drag")
        clickToolbar()

        for title in ["Example", "Beta"] {
            let tile = element("favorite-\(title)")
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            tile.rightClick()
            let remove = app.menuItems["Remove from Favorites"]
            XCTAssertTrue(remove.waitForExistence(timeout: 5))
            remove.click()
            XCTAssertTrue(waitForNonExistence(of: tile, timeout: 5))
        }
        XCTAssertFalse(element("favorites-drop-zone").exists, "No drop zone without a drag")

        cancelledDrag(element("today-tab-Beta"))
        XCTAssertTrue(element("favorites-drop-zone").waitForExistence(timeout: 5),
                      "Empty Favorites should show a drop zone while a tab is dragged")
        attachScreenshot("6 Empty Favorites drop zone during a drag")

        clickToolbar()
        XCTAssertTrue(waitForNonExistence(of: element("favorites-drop-zone"), timeout: 5),
                      "The next click should clear a cancelled drag")
        element("today-tab-Beta").click()
        XCTAssertFalse(element("favorites-drop-zone").exists, "A plain click must not start a drag")
        attachScreenshot("7 After the cancelled drag")

        // 6. Archiving a pinned tab removes it from the sidebar.
        let alphaRow = element("pinned-tab-Alpha")
        XCTAssertTrue(alphaRow.waitForExistence(timeout: 5))
        waitUntilSettled(alphaRow)
        alphaRow.rightClick()
        let archive = app.menuItems["Archive Tab"]
        XCTAssertTrue(archive.waitForExistence(timeout: 5), "Tab context menu should offer Archive Tab")
        archive.click()
        let alphaArchived = waitForNonExistence(of: element("pinned-tab-Alpha"), timeout: 5)
        attachScreenshot("8 Pinned Alpha archived")
        XCTAssertTrue(alphaArchived, "Archiving should remove the tab from the sidebar")
    }

    // MARK: Helpers

    /// Drag-and-drop events the app recorded (only in -ArcXUITest mode).
    private func dropLog() -> String {
        let log = element("drop-log")
        return log.exists ? (log.label.isEmpty ? (log.value as? String ?? "") : log.label) : "<no drop-log element>"
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func drag(_ source: XCUIElement, to target: XCUIElement) {
        XCTAssertTrue(source.waitForExistence(timeout: 5), "Missing drag source \(source)")
        XCTAssertTrue(target.waitForExistence(timeout: 5), "Missing drop target \(target)")
        // Rows animate into place after the previous drop; grab them once they have settled.
        waitUntilSettled(source)
        waitUntilSettled(target)
        source.click(forDuration: 0.6, thenDragTo: target, withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    /// Drags `source` onto the sidebar toolbar, which accepts no drops.
    private func cancelledDrag(_ source: XCUIElement) {
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        waitUntilSettled(source)
        let start = source.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.click(forDuration: 0.6, thenDragTo: toolbarPoint(), withVelocity: .slow, thenHoldForDuration: 0.6)
    }

    private func clickToolbar() {
        toolbarPoint().click()
    }

    /// Empty toolbar space right of the traffic lights.
    private func toolbarPoint() -> XCUICoordinate {
        app.windows.firstMatch.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 110, dy: 20))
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
