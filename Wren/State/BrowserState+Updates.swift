import AppKit

extension BrowserState {
    /// Automatic update checks run only in the real app: never in UI tests or unit tests.
    static var runsAutomaticUpdateChecks: Bool {
        !UITestSupport.isActive && !UpdateController.isRunningUnitTests
    }

    /// The once-a-day check, a few seconds after the window is up so it never slows startup. It is
    /// silent unless there is a newer version (see `UpdateController.check(_:now:)`).
    func scheduleAutomaticUpdateCheck() {
        guard Self.runsAutomaticUpdateChecks else { return }
        let updates = self.updates
        Task {
            try? await Task.sleep(for: .seconds(5))
            await updates.check(.automatic)
        }
    }

    /// Wren › Check for Updates…: checks now and always reports what it found. An update shows the
    /// update card; while the Welcome Tour or the command bar is open the card waits, so an alert
    /// says so. "Up to date" and errors are alerts.
    func checkForUpdatesFromMenu() {
        let updates = self.updates
        Task {
            let outcome = await updates.check(.manual)
            switch outcome {
            case .available(let info), .skipped(let info):
                if onboardingVisible || commandBarVisible {
                    showUpdateAlert(title: "Wren \(info.version) is available",
                                    message: "It will appear in the corner of the window when you close the "
                                        + (onboardingVisible ? "Welcome Tour." : "command bar."))
                }
            case .upToDate:
                showUpdateAlert(title: "You're up to date",
                                message: "Wren \(updates.currentVersion) is the newest version.")
            case .failed(let message):
                showUpdateAlert(title: "Couldn't check for updates", message: message)
            case .busy:
                showUpdateAlert(title: "Already checking for updates",
                                message: "The result will show in a moment.")
            case .notDue:
                break
            }
        }
    }

    private func showUpdateAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
