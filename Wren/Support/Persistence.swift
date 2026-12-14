import Foundation

/// JSON files in ~/Library/Containers/local.wren.browser/Data/Library/Application Support/Wren
/// (a fresh temporary directory when running UI tests).
enum Persistence {
    static let sessionFile = "session.json"
    static let historyFile = "history.json"
    static let bookmarksFile = "bookmarks.json"
    static let archiveFile = "archive.json"

    static let directory: URL = {
        let base: URL
        if UITestSupport.isActive {
            base = FileManager.default.temporaryDirectory
                .appendingPathComponent("WrenUITest-\(UUID().uuidString)", isDirectory: true)
        } else {
            base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("Wren", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }()

    /// True when any of Wren's saved files exists, so this is not a brand-new install.
    static var hasSavedData: Bool {
        [sessionFile, historyFile, bookmarksFile, archiveFile].contains { name in
            FileManager.default.fileExists(atPath: directory.appendingPathComponent(name).path)
        }
    }

    private static let writeQueue = DispatchQueue(label: "wren.persistence", qos: .utility)

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        let url = directory.appendingPathComponent(name)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func save<T: Encodable>(_ value: T, to name: String, synchronously: Bool = false) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let url = directory.appendingPathComponent(name)
        if synchronously {
            writeQueue.sync { try? data.write(to: url, options: .atomic) }
        } else {
            writeQueue.async { try? data.write(to: url, options: .atomic) }
        }
    }
}
