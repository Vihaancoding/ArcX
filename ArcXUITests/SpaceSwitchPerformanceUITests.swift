import XCTest

/// Switches Spaces many times with a heavy session and prints how long ArcX spent inside each
/// switch (measured in the app by PerfProbe), so the delay has numbers rather than impressions.
final class SpaceSwitchPerformanceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-ArcXUITest", "-ArcXScenario", "switching", "-ArcXWindow", "1280x800"]
        app.launch()
        app.activate()
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    func testSpaceSwitchTimings() throws {
        XCTAssertTrue(element("space-Personal").waitForExistence(timeout: 20))
        for _ in 1...10 {
            app.typeKey("2", modifierFlags: .control)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            app.typeKey("1", modifierFlags: .control)
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
        let probe = element("perf-summary")
        XCTAssertTrue(probe.waitForExistence(timeout: 5))
        let summary = probe.label.isEmpty ? ((probe.value as? String) ?? "") : probe.label
        if summary.isEmpty { print("PERF probe empty: \(probe.debugDescription)") }
        print("PERF space-switch: \(summary)")
        let attachment = XCTAttachment(string: summary)
        attachment.name = "space switch timings"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(summary.contains("selectSpace"), "the app should report timings: \(summary)")
    }

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
}
