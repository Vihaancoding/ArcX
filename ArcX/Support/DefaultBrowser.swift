import AppKit

/// Whether ArcX is the app macOS uses for web links, and the request to make it so.
enum DefaultBrowser {
    private static let probe = URL(string: "https://example.com/")!

    @MainActor static var isDefault: Bool {
        guard let handler = NSWorkspace.shared.urlForApplication(toOpen: probe) else { return false }
        return handler.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    /// Asks macOS to use ArcX for http and https. macOS shows its own confirmation. Returns a
    /// sentence for the user when something went wrong.
    @MainActor static func makeDefault() async -> String? {
        do {
            for scheme in ["https", "http"] {
                try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme)
            }
            return nil
        } catch {
            return "macOS didn't change it (\(error.localizedDescription)). You can also choose ArcX in System Settings › Desktop & Dock › Default web browser."
        }
    }
}
