import Foundation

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
}
