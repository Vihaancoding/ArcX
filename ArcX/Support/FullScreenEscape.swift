import AppKit

/// Esc steps back out of full screen one level at a time, like Arc: the first Esc closes a page's own
/// full screen (a video, say) and returns to the browser window; a second Esc a moment later takes the
/// window itself out of full screen. A lone Esc in a full-screen window still goes to the page, so web
/// apps keep their Esc.
@MainActor
final class FullScreenEscape {
    /// How long after one Esc a second one counts as "again".
    static let repeatWindow: TimeInterval = 2.0

    /// What a key press should do. Kept free of AppKit so unit tests can drive it.
    struct Input {
        var now: TimeInterval
        var lastEscape: TimeInterval?
        var windowIsFullScreen: Bool
        var pageIsFullScreen: Bool
        var somethingElseWantsEsc: Bool
    }

    enum Outcome: Equatable {
        /// Leave the key to the page or whatever is in front.
        case passThrough
        /// Remember this press, then leave the key alone.
        case recordAndPassThrough
        /// Take the window out of full screen and swallow the key.
        case exitWindowFullScreen
    }

    static func outcome(for input: Input) -> Outcome {
        if input.somethingElseWantsEsc { return .passThrough }
        // The page's full screen takes the key first; remember it so the next Esc steps out of the window.
        if input.pageIsFullScreen { return .recordAndPassThrough }
        guard input.windowIsFullScreen else { return .passThrough }
        if let last = input.lastEscape, input.now - last <= repeatWindow {
            return .exitWindowFullScreen
        }
        return .recordAndPassThrough
    }

    private var monitor: Any?
    private var lastEscape: TimeInterval?
    private weak var state: BrowserState?

    func start(state: BrowserState) {
        guard monitor == nil else { return }
        self.state = state
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard event.keyCode == 53, !event.isARepeat,
              event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
              let state else { return false }
        let window = event.window ?? NSApp.keyWindow
        let input = Input(
            now: event.timestamp,
            lastEscape: lastEscape,
            windowIsFullScreen: window?.styleMask.contains(.fullScreen) ?? false,
            pageIsFullScreen: state.allTabs.contains { tab in
                tab.webView.map { $0.fullscreenState != .notInFullscreen } ?? false
            },
            somethingElseWantsEsc: state.commandBarVisible || state.findBarVisible || state.peekTab != nil
                || state.renamingTabID != nil || state.onboardingVisible || state.libraryVisible
                || state.sidebarHeldOpen || window?.attachedSheet != nil)
        switch Self.outcome(for: input) {
        case .passThrough:
            lastEscape = nil
            return false
        case .recordAndPassThrough:
            lastEscape = event.timestamp
            return false
        case .exitWindowFullScreen:
            lastEscape = nil
            window?.toggleFullScreen(nil)
            return true
        }
    }
}
