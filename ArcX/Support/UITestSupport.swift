import AppKit

/// Launching with `-ArcXUITest` (used by the ArcXUITests target) keeps state in a throwaway
/// directory and starts from a fixed, seeded session instead of the user's data.
enum UITestSupport {
    static let isActive = ProcessInfo.processInfo.arguments.contains("-ArcXUITest")

    /// Value following `name` in the launch arguments, e.g. `-ArcXScenario stress`.
    static func argument(_ name: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: name), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// Which seeded session to start from: "default", "favorites" or "stress" (UI audit data).
    static var scenario: String { argument("-ArcXScenario") ?? "default" }

    /// `-ArcXWindow 760x520` sizes the window for layout checks.
    static var windowSize: CGSize? {
        guard let value = argument("-ArcXWindow") else { return nil }
        let parts = value.split(separator: "x").compactMap { Double($0) }
        return parts.count == 2 ? CGSize(width: parts[0], height: parts[1]) : nil
    }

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
        if ProcessInfo.processInfo.arguments.contains("-ArcXDark") {
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        guard isActive,
              let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.isVisible }),
              let screen = window.screen ?? NSScreen.main else { return }
        let visible = screen.visibleFrame
        let wanted = windowSize ?? CGSize(width: 1100, height: 760)
        let size = NSSize(width: min(wanted.width, visible.width), height: min(wanted.height, visible.height))
        window.setFrame(NSRect(x: visible.minX, y: visible.maxY - size.height, width: size.width, height: size.height),
                        display: true)
    }
}
