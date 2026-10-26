import AppKit

/// Launching with `-ArcXUITest` (used by the ArcXUITests target) keeps state in a throwaway
/// directory and starts from a fixed, seeded session instead of the user's data.
enum UITestSupport {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-ArcXUITest")

    /// A tiny local page whose title is `title`, so tests never touch the network.
    static func page(_ title: String) -> URL {
        let html = "<title>\(title)</title><h1>\(title)</h1>"
        let encoded = html.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? title
        return URL(string: "data:text/html;charset=utf-8,\(encoded)")!
    }

    /// CI displays can be smaller than the default window, which would push the sidebar
    /// off-screen. Fit the main window inside the visible screen area instead.
    @MainActor
    static func fitMainWindowToScreen() {
        guard isActive,
              let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.isVisible }),
              let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let size = NSSize(width: min(1100, visible.width), height: min(760, visible.height))
        window.setFrame(NSRect(x: visible.minX, y: visible.maxY - size.height, width: size.width, height: size.height),
                        display: true)
    }
}
