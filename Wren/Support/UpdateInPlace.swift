import AppKit
import Foundation

/// Installs a downloaded update over the running app: check the signature, unpack, check what
/// came out, swap the app in `/Applications`, relaunch. Any failure leaves the installed app
/// untouched and Wren falls back to the disk image.
enum UpdateInPlace {
    enum Failure: LocalizedError, Equatable {
        case badSignature
        case unzipFailed
        case wrongApp(String)
        case cannotReplace

        var errorDescription: String? {
            switch self {
            case .badSignature:
                return "The update's signature didn't match, so it wasn't installed."
            case .unzipFailed:
                return "The update couldn't be unpacked."
            case .wrongApp(let detail):
                return "The update wasn't the app Wren expected (\(detail)), so it wasn't installed."
            case .cannotReplace:
                return "Wren couldn't replace itself in Applications."
            }
        }
    }

    /// The real home folder, not the sandbox container's.
    static func realHomeDirectory() -> URL {
        if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
            return URL(fileURLWithPath: String(cString: directory), isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }

    /// Wren can replace itself only when it runs from /Applications (or ~/Applications) in a folder
    /// the user can write to. Run from a disk image or a quarantined download, it can't.
    static func canReplace(bundleURL: URL = Bundle.main.bundleURL,
                           home: URL = UpdateInPlace.realHomeDirectory()) -> Bool {
        let path = bundleURL.standardizedFileURL.path
        guard !path.contains("/AppTranslocation/"),
              path.hasPrefix("/Applications/") || path.hasPrefix(home.standardizedFileURL.path + "/Applications/") else {
            return false
        }
        return FileManager.default.isWritableFile(atPath: bundleURL.deletingLastPathComponent().path)
    }

    /// Verifies and unpacks `zip` inside `workDirectory`, and returns the new `Wren.app`.
    /// Blocking: call it off the main thread.
    static func prepare(zip: URL, signatureBase64: String, expectedVersion: String, expectedBundleID: String,
                        publicKeyBase64: String, workDirectory: URL) throws -> URL {
        let data = try Data(contentsOf: zip, options: .mappedIfSafe)
        guard UpdateSigning.isValid(signatureBase64: signatureBase64, for: data, publicKeyBase64: publicKeyBase64) else {
            throw Failure.badSignature
        }
        let destination = workDirectory.appendingPathComponent("wren-update-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, destination.path]
        do {
            try ditto.run()
            ditto.waitUntilExit()
        } catch {
            throw Failure.unzipFailed
        }
        guard ditto.terminationStatus == 0 else { throw Failure.unzipFailed }

        let app = destination.appendingPathComponent("Wren.app", isDirectory: true)
        guard let bundle = Bundle(url: app) else { throw Failure.wrongApp("no Wren.app inside") }
        guard bundle.bundleIdentifier == expectedBundleID else { throw Failure.wrongApp("a different app") }
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        guard version == expectedVersion else { throw Failure.wrongApp("version \(version ?? "unknown")") }
        guard let executable = bundle.executableURL, FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw Failure.wrongApp("no program inside")
        }
        stripQuarantine(from: app)
        return app
    }

    /// Files a sandboxed app writes are marked "downloaded from the internet", which would make
    /// macOS block the new app again. The update has just passed the signature check, so the mark
    /// is removed from it.
    static func stripQuarantine(from app: URL) {
        let attribute = "com.apple.quarantine"
        _ = removexattr(app.path, attribute, XATTR_NOFOLLOW)
        guard let walker = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in walker { _ = removexattr(url.path, attribute, XATTR_NOFOLLOW) }
    }

    /// Puts `newApp` where `bundle` is. The old app stays until the new one is in place.
    static func swap(newApp: URL, over bundle: URL) throws {
        do {
            _ = try FileManager.default.replaceItemAt(bundle, withItemAt: newApp)
        } catch {
            throw Failure.cannotReplace
        }
    }

    /// Opens the app at `bundle` as a new instance, then quits this one.
    @MainActor
    static func relaunch(_ bundle: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}
