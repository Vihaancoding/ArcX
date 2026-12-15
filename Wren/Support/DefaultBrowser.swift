import AppKit

/// Asks macOS to make Wren the app that opens http and https links. macOS shows its own
/// confirmation dialog; Wren can't change the setting silently.
enum DefaultBrowser {
    static var isWren: Bool {
        guard let https = URL(string: "https://example.com"),
              let handler = NSWorkspace.shared.urlForApplication(toOpen: https) else { return false }
        return Bundle(url: handler)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    @MainActor
    static func request(completion: @escaping @MainActor (Error?) -> Void) {
        let workspace = NSWorkspace.shared
        let app = Bundle.main.bundleURL
        workspace.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") { firstError in
            workspace.setDefaultApplication(at: app, toOpenURLsWithScheme: "https") { secondError in
                Task { @MainActor in completion(firstError ?? secondError) }
            }
        }
    }
}
