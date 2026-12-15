import Foundation
import CryptoKit

// In-app update checks. Wren is ad-hoc signed and not notarized, so it cannot replace itself the way
// Sparkle-style updaters do. What it does instead: ask GitHub for the latest release, compare its
// version with the running one, and, if the user wants it, download the disk image to Downloads,
// check it against the published SHA-256 and open it, so the usual drag-to-Applications window
// appears. Everything that touches the network goes through `UpdateTransport`, which tests replace.

// MARK: - Versions

/// A dotted numeric version such as `1.0.10`. A leading `v` is ignored, missing components count as
/// 0 (so `1.0` equals `1.0.0`), and anything after `-` (pre-release) or `+` (build metadata) is set
/// aside: a pre-release sorts just below the same version without one.
struct AppVersion: Comparable, CustomStringConvertible {
    let components: [Int]
    let isPrerelease: Bool

    /// Nil when `string` is not a version: empty, non-numeric or malformed components.
    init?(_ string: String) {
        var text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let first = text.first, first == "v" || first == "V" {
            text.removeFirst()
        }
        var prerelease = false
        if let cut = text.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            prerelease = text[cut] == "-"
            text = String(text[..<cut])
        }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard !parts.isEmpty, parts.count <= 6 else { return nil }
        var numbers: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(part) else {
                return nil
            }
            numbers.append(value)
        }
        components = numbers
        isPrerelease = prerelease
    }

    var description: String {
        components.map(String.init).joined(separator: ".")
    }

    private func component(_ index: Int) -> Int {
        index < components.count ? components[index] : 0
    }

    static func == (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count where lhs.component(index) != rhs.component(index) {
            return false
        }
        return lhs.isPrerelease == rhs.isPrerelease
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = lhs.component(index)
            let right = rhs.component(index)
            if left != right { return left < right }
        }
        return lhs.isPrerelease && !rhs.isPrerelease
    }

    /// True only when both strings parse and `candidate` is strictly newer. Unparsable means "not newer".
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let new = AppVersion(candidate), let old = AppVersion(current) else { return false }
        return old < new
    }
}

// MARK: - GitHub release

/// The parts of `GET /repos/{owner}/{repo}/releases/latest` that Wren reads.
struct GitHubRelease: Decodable, Equatable {
    struct Asset: Decodable, Equatable {
        let name: String
        let browserDownloadURL: URL
        let size: Int

        enum CodingKeys: String, CodingKey {
            case name, size
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let name: String?
    let body: String?
    let htmlURL: URL?
    let prerelease: Bool
    let draft: Bool
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case name, body, prerelease, draft, assets
        case tagName = "tag_name"
        case htmlURL = "html_url"
    }

    init(tagName: String, name: String? = nil, body: String? = nil, htmlURL: URL? = nil,
         prerelease: Bool = false, draft: Bool = false, assets: [Asset] = []) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.prerelease = prerelease
        self.draft = draft
        self.assets = assets
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tagName = try container.decode(String.self, forKey: .tagName)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        body = try container.decodeIfPresent(String.self, forKey: .body)
        htmlURL = try container.decodeIfPresent(URL.self, forKey: .htmlURL)
        prerelease = try container.decodeIfPresent(Bool.self, forKey: .prerelease) ?? false
        draft = try container.decodeIfPresent(Bool.self, forKey: .draft) ?? false
        assets = try container.decodeIfPresent([Asset].self, forKey: .assets) ?? []
    }
}

/// A newer release the user can be told about.
struct UpdateInfo: Equatable, Identifiable {
    /// The version without the tag's `v`, e.g. "1.0.2".
    let version: String
    /// The first lines of the release notes as plain text (never rendered as HTML or Markdown).
    let notes: String
    /// The release page on github.com.
    let releaseURL: URL
    /// The disk image, and the `.sha256` file it is checked against. Without both, Wren won't
    /// download anything and offers the release page instead.
    let dmg: GitHubRelease.Asset?
    let checksum: GitHubRelease.Asset?
    /// The zipped app and its signature, for installing without the disk image.
    var zip: GitHubRelease.Asset? = nil
    var signature: GitHubRelease.Asset? = nil

    var id: String { version }
    var canDownload: Bool { dmg != nil && checksum != nil }
    var hasSignedZip: Bool { zip != nil && signature != nil }
}

/// Decides whether a release is an update for the running version, and which files to use.
enum UpdateDecision {
    static let releasesPage = URL(string: "https://github.com/Vihaancoding/Wren/releases")!
    /// Release pages and assets must live under this path on github.com.
    static let repositoryPath = "/vihaancoding/wren/releases/"
    /// No disk image of Wren comes anywhere near this; anything larger is not ours.
    static let maxDMGBytes = 1_000_000_000
    static let maxNoteLines = 4
    static let maxNoteCharacters = 280

    /// The update `release` offers over `currentVersion`, or nil: a draft, a pre-release (flagged,
    /// or with a `-suffix` tag), an unparsable tag, or a version that is not newer.
    static func update(from release: GitHubRelease, currentVersion: String) -> UpdateInfo? {
        guard !release.draft, !release.prerelease,
              let remote = AppVersion(release.tagName), !remote.isPrerelease,
              let current = AppVersion(currentVersion), current < remote else { return nil }
        let version = remote.description
        let dmg = pickDMG(release.assets, version: version)
        let checksum = dmg.flatMap { image in
            release.assets.first { $0.name == image.name + ".sha256" && isTrusted($0.browserDownloadURL) }
        }
        let page = release.htmlURL.flatMap { isTrusted($0) ? $0 : nil } ?? releasesPage
        let zip = release.assets.first {
            $0.name == "Wren-\(version).zip" && isTrusted($0.browserDownloadURL) && $0.size > 0 && $0.size <= maxDMGBytes
        }
        let signature = zip.flatMap { archive in
            release.assets.first { $0.name == archive.name + ".sig" && isTrusted($0.browserDownloadURL) && $0.size <= 4096 }
        }
        return UpdateInfo(version: version, notes: excerpt(release.body), releaseURL: page,
                          dmg: dmg, checksum: checksum, zip: zip, signature: signature)
    }

    /// `Wren-<version>.dmg` if the release has it, otherwise its first disk image.
    static func pickDMG(_ assets: [GitHubRelease.Asset], version: String) -> GitHubRelease.Asset? {
        let images = assets.filter { asset in
            asset.name.lowercased().hasSuffix(".dmg") && isTrusted(asset.browserDownloadURL)
                && asset.size > 0 && asset.size <= maxDMGBytes
        }
        return images.first { $0.name == "Wren-\(version).dmg" } ?? images.first
    }

    /// Only https URLs on github.com under this repository's releases.
    static func isTrusted(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host?.lowercased() == "github.com"
            && url.path.lowercased().hasPrefix(repositoryPath)
    }

    /// The first few non-empty lines of the notes as plain text: HTML tags, Markdown link syntax,
    /// heading, list and quote markers, emphasis and control characters are removed, and the result
    /// is capped. The card shows it with `Text(verbatim:)`, so nothing is interpreted.
    static func excerpt(_ body: String?, maxLines: Int = maxNoteLines,
                        maxCharacters: Int = maxNoteCharacters) -> String {
        guard let body else { return "" }
        var lines: [String] = []
        for raw in body.components(separatedBy: .newlines) {
            let scalars = raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
            let line = plain(String(String.UnicodeScalarView(scalars)))
            guard !line.isEmpty else { continue }
            lines.append(line)
            if lines.count >= maxLines { break }
        }
        let text = lines.joined(separator: "\n")
        guard text.count > maxCharacters else { return text }
        let cut = String(text.prefix(max(0, maxCharacters - 1))).trimmingCharacters(in: .whitespacesAndNewlines)
        return cut + "…"
    }

    private static func plain(_ line: String) -> String {
        var text = line
        text = text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "!?\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        text = text.trimmingCharacters(in: .whitespaces)
        text = text.replacingOccurrences(of: "^(#{1,6}\\s+|[-*+]\\s+|>\\s*)", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "[*`]+", with: "", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - Checksums

enum UpdateChecksum {
    /// The hash in a `shasum -a 256` line (`<64 hex>  Wren-1.0.2.dmg`), lowercased, or nil when the
    /// file is malformed.
    static func parse(_ data: Data) -> String? {
        guard !data.isEmpty, data.count <= 4096, let text = String(data: data, encoding: .utf8) else { return nil }
        let tokens = text.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" || $0 == "\r" })
        guard let first = tokens.first else { return nil }
        let hash = first.lowercased()
        let hex = Set("0123456789abcdef")
        guard hash.count == 64, hash.allSatisfy({ hex.contains($0) }) else { return nil }
        return hash
    }

    /// The SHA-256 of the file at `url`, as lowercase hex. Reads in 1 MB chunks.
    static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Placing the download

enum UpdateInstaller {
    /// Moves the downloaded `file` into `directory` under a hidden temporary name, checks its
    /// SHA-256 and only then gives it its final name. A mismatch deletes it. An existing file is
    /// never overwritten: an identical one is reused, a different one gets " (1)", " (2)"… instead.
    static func place(_ file: URL, named name: String, in directory: URL, expectedSHA256: String) throws -> URL {
        let manager = FileManager.default
        let finalName = sanitized(name)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let partial = directory.appendingPathComponent(".\(finalName).\(UUID().uuidString.prefix(8)).partial")
        do {
            try manager.moveItem(at: file, to: partial)
        } catch {
            try? manager.removeItem(at: file)
            throw error
        }
        do {
            let actual = try UpdateChecksum.sha256(of: partial)
            guard actual == expectedSHA256.lowercased() else { throw UpdateError.checksumMismatch }
            for index in 0..<1000 {
                let candidate = directory.appendingPathComponent(candidateName(finalName, index))
                if !manager.fileExists(atPath: candidate.path) {
                    try manager.moveItem(at: partial, to: candidate)
                    return candidate
                }
                if (try? UpdateChecksum.sha256(of: candidate)) == actual {
                    try? manager.removeItem(at: partial)
                    return candidate
                }
            }
            throw CocoaError(.fileWriteFileExists)
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
    }

    /// "Wren-1.0.2.dmg", then "Wren-1.0.2 (1).dmg", "Wren-1.0.2 (2).dmg"…
    static func candidateName(_ name: String, _ index: Int) -> String {
        guard index > 0 else { return name }
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        return ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
    }

    /// The asset name as a plain file name: no folders, no colons, never hidden.
    static func sanitized(_ name: String) -> String {
        let last = (name as NSString).lastPathComponent.replacingOccurrences(of: ":", with: "-")
        return last.isEmpty || last.hasPrefix(".") ? "Wren-update.dmg" : last
    }
}

// MARK: - Errors

enum UpdateError: LocalizedError, Equatable {
    case http(Int)
    case tooLarge
    case badResponse
    case noDownload
    case malformedChecksum
    case checksumMismatch
    case noDownloadsFolder

    var errorDescription: String? {
        switch self {
        case .http(403), .http(429):
            return "GitHub's limit for update checks was reached. Try again in an hour."
        case .http(404):
            return "No release has been published yet."
        case .http(let code):
            return "GitHub answered with error \(code)."
        case .tooLarge:
            return "The file from GitHub was larger than expected."
        case .badResponse:
            return "GitHub's answer couldn't be read."
        case .noDownload:
            return "This release has no disk image with a checksum. Download it from the release page instead."
        case .malformedChecksum:
            return "The release's checksum file is malformed, so the download can't be verified."
        case .checksumMismatch:
            return "The download didn't match its published checksum, so it was deleted."
        case .noDownloadsFolder:
            return "Wren couldn't find your Downloads folder."
        }
    }

    /// A short sentence for the card and Settings.
    static func message(for error: Error) -> String {
        if let error = error as? UpdateError {
            return error.errorDescription ?? "Something went wrong."
        }
        if let error = error as? UpdateInPlace.Failure {
            return (error.errorDescription ?? "The update couldn't be installed.") + " You can download the disk image instead."
        }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost:
                return "You're offline."
            case .timedOut:
                return "GitHub didn't answer in time."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "GitHub couldn't be reached."
            default:
                return error.localizedDescription
            }
        }
        if error is DecodingError {
            return UpdateError.badResponse.errorDescription ?? "GitHub's answer couldn't be read."
        }
        return error.localizedDescription
    }
}

// MARK: - Preferences

/// Update settings, in the injectable defaults so tests use a throwaway suite.
struct UpdatePreferences {
    static let automaticKey = "updatesCheckAutomatically"
    static let lastCheckKey = "updatesLastCheck"
    static let skippedVersionKey = "updatesSkippedVersion"
    /// Automatic checks run at most this often.
    static let interval: TimeInterval = 24 * 60 * 60

    let defaults: UserDefaults

    /// On unless the user turned it off.
    var checksAutomatically: Bool {
        get { defaults.object(forKey: Self.automaticKey) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Self.automaticKey) }
    }

    var lastCheck: Date? {
        get { defaults.object(forKey: Self.lastCheckKey) as? Date }
        nonmutating set {
            if let newValue {
                defaults.set(newValue, forKey: Self.lastCheckKey)
            } else {
                defaults.removeObject(forKey: Self.lastCheckKey)
            }
        }
    }

    /// The version the user chose "Skip This Version" for. Automatic checks stay quiet about it.
    var skippedVersion: String? {
        get { defaults.string(forKey: Self.skippedVersionKey) }
        nonmutating set {
            if let newValue {
                defaults.set(newValue, forKey: Self.skippedVersionKey)
            } else {
                defaults.removeObject(forKey: Self.skippedVersionKey)
            }
        }
    }

    /// Automatic checks are on and the last check is at least 24 hours old (or never happened, or
    /// is in the future because the clock was set back).
    func isAutomaticCheckDue(now: Date = Date()) -> Bool {
        guard checksAutomatically else { return false }
        guard let last = lastCheck, last <= now else { return true }
        return now.timeIntervalSince(last) >= Self.interval
    }
}

// MARK: - Network

/// The only requests Wren makes for updates. They carry a generic User-Agent and an Accept header,
/// no cookies, and nothing that identifies the user or this Mac.
enum UpdateRequests {
    static let latestReleaseURL = URL(string: "https://api.github.com/repos/Vihaancoding/Wren/releases/latest")!

    static func request(_ url: URL, accept: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Wren", forHTTPHeaderField: "User-Agent")
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        return request
    }

    static var latestRelease: URLRequest {
        request(latestReleaseURL, accept: "application/vnd.github+json")
    }
}

/// How update checks reach the network. Tests pass closures that return fixtures.
struct UpdateTransport {
    /// Fetches a small response (the release JSON, the `.sha256` file).
    var fetch: (URLRequest) async throws -> Data
    /// Downloads a large file to a temporary location and returns it. The `Int64` is the expected
    /// size; progress is reported as a fraction from 0 to 1, on any thread.
    var download: (URLRequest, Int64, @escaping (Double) -> Void) async throws -> URL

    static var live: UpdateTransport {
        UpdateTransport(
            fetch: { request in try await LiveUpdateNetwork.fetch(request) },
            download: { request, expected, progress in
                try await LiveUpdateNetwork.download(request, expectedBytes: expected, progress: progress)
            })
    }
}

enum LiveUpdateNetwork {
    static let maxFetchBytes = 2_000_000

    static func makeSession(delegate: URLSessionDelegate? = nil) -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60 * 30
        return URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    static func fetch(_ request: URLRequest) async throws -> Data {
        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw UpdateError.http(http.statusCode)
        }
        guard data.count <= maxFetchBytes else { throw UpdateError.tooLarge }
        return data
    }

    static func download(_ request: URLRequest, expectedBytes: Int64,
                         progress: @escaping (Double) -> Void) async throws -> URL {
        let delegate = UpdateDownloadDelegate(expectedBytes: expectedBytes, progress: progress)
        let session = makeSession(delegate: delegate)
        defer { session.finishTasksAndInvalidate() }
        let task = session.downloadTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                delegate.begin(task, continuation: continuation)
            }
        } onCancel: {
            task.cancel()
        }
    }
}

/// Reports progress for one download and hands its file over before URLSession deletes it.
final class UpdateDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let expectedBytes: Int64
    private let progress: (Double) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<URL, Error>?

    init(expectedBytes: Int64, progress: @escaping (Double) -> Void) {
        self.expectedBytes = expectedBytes
        self.progress = progress
    }

    func begin(_ task: URLSessionDownloadTask, continuation: CheckedContinuation<URL, Error>) {
        lock.lock()
        self.continuation = continuation
        lock.unlock()
        task.resume()
    }

    private func finish(_ result: Result<URL, Error>) {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(with: result)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        let limit = Int64(UpdateDecision.maxDMGBytes)
        if totalBytesWritten > limit {
            downloadTask.cancel()
            finish(.failure(UpdateError.tooLarge))
            return
        }
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedBytes
        guard total > 0 else { return }
        progress(min(1, Double(totalBytesWritten) / Double(total)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            finish(.failure(UpdateError.http(http.statusCode)))
            return
        }
        // URLSession deletes `location` when this returns, so move it now.
        let destination = FileManager.default.temporaryDirectory
            .appendingPathComponent("Wren-update-\(UUID().uuidString).download")
        do {
            try FileManager.default.moveItem(at: location, to: destination)
            finish(.success(destination))
        } catch {
            finish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // After a successful file hand-over the continuation is already gone and this does nothing.
        finish(.failure(error ?? UpdateError.badResponse))
    }
}
