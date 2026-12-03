import XCTest

/// Space Settings › Profile. The `-ArcXUITest` session seeds "Personal" on the "Default"
/// profile and "Work" on the "Work" profile.
final class SpaceProfileUITests: XCTestCase {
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

    func testChangeSpaceProfileAndCreateProfileFromSpaceSettings() throws {
        // 1. The Work space starts on the Work profile.
        var picker = openSpaceSettings("Work")
        XCTAssertEqual(picker.value as? String, "Work")
        attachScreenshot("1 Work space settings")

        // 2. Share the Default profile with Personal.
        choose("Default", in: picker)
        XCTAssertEqual(picker.value as? String, "Default")
        app.buttons["Save"].click()
        XCTAssertTrue(waitForNonExistence(of: picker, timeout: 5))

        picker = openSpaceSettings("Work")
        XCTAssertEqual(picker.value as? String, "Default", "The new profile should be saved on the space")

        // 3. "Create New Profile…" asks for a name and makes the space use the new profile.
        choose("Create New Profile…", in: picker)
        let nameField = element("new-profile-name-field")
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.click()
        nameField.typeText("School")
        // A system dialog (e.g. the Caps Lock notice) can swallow keystrokes mid-typing on a
        // developer's Mac; retype once from a clean field rather than failing on the environment.
        if (nameField.value as? String) != "School" {
            nameField.typeKey("a", modifierFlags: .command)
            nameField.typeText("School")
        }
        attachScreenshot("2 Creating a profile from Space Settings")
        app.buttons["Save"].click()
        XCTAssertTrue(waitForNonExistence(of: picker, timeout: 5))

        picker = openSpaceSettings("Work")
        XCTAssertEqual(picker.value as? String, "School")
        attachScreenshot("3 Work on the new School profile")
        app.buttons["Cancel"].click()
    }

    // MARK: Helpers

    /// Right-clicks the space's icon, picks Space Settings… and returns the Profile picker.
    private func openSpaceSettings(_ space: String) -> XCUIElement {
        let icon = element("space-\(space)")
        XCTAssertTrue(icon.waitForExistence(timeout: 20), "Space icon \(space) should be in the sidebar")
        icon.rightClick()
        let item = app.menuItems["Space Settings…"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Space context menu should offer Space Settings…")
        item.click()
        let picker = app.popUpButtons.matching(identifier: "space-profile-picker").firstMatch
        XCTAssertTrue(picker.waitForExistence(timeout: 5), "Space Settings should have a Profile picker")
        return picker
    }

    private func choose(_ title: String, in picker: XCUIElement) {
        picker.click()
        let item = picker.menuItems[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "Profile picker should list \(title)")
        item.click()
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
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
