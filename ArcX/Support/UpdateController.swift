import Foundation
import AppKit

/// Runs update checks and the download, and drives the update card and the Settings status line.
/// Owned by `BrowserState`. Nothing here runs on its own: `BrowserState` starts the automatic check
/// after launch (never in UI tests or unit tests), and the menu and Settings start manual ones.
@MainActor
final class UpdateController: ObservableObject {
    enum Trigger: Equatable {
        /// The once-a-day check after launch: throttled, and silent unless there is an update.
        case automatic
        /// Help › Check for Updates… or Settings › Check Now: always runs and always reports.
        case manual
    }

    enum Outcome: Equatable {
        case upToDate
        case available(UpdateInfo)
        /// Found, but the user chose "Skip This Version" for it (automatic checks only).
        case skipped(UpdateInfo)
        case failed(String)
        /// Automatic checks are off, or the last one was less than 24 hours ago.
        case notDue
        /// Another check is still running.
        case busy
    }

    /// What Settings shows under "Check Now".
    enum CheckStatus: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case failed(String)
    }

    /// Where the download is.
    enum Phase: Equatable {
        case idle
        case downloading(Double)
        case verifying
        case opening
        case opened(URL)
        case failed(String)

        var isBusy: Bool {
            switch self {
            case .downloading, .verifying, .opening: return true
            case .idle, .opened, .failed: return false
            }
        }
    }

    /// True inside a unit-test run (the app is the test host there), so launch never checks.
    nonisolated static let isRunningUnitTests: Bool =
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil

    /// The running app's `CFBundleShortVersionString`.
    nonisolated static var bundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    @Published private(set) var checkStatus: CheckStatus = .idle
    /// The newer release last found, if any.
    @Published private(set) var available: UpdateInfo?
    /// The card should show (it still waits for the Welcome Tour and the command bar to close).
    @Published private(set) var cardRequested = false
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastChecked: Date?

    let currentVersion: String
    let preferences: UpdatePreferences
    var transport: UpdateTransport
    var downloadsDirectory: () -> URL?
    var openFile: (URL) -> Void
    private var downloadTask: Task<Void, Never>?
    private var checking = false

    init(defaults: UserDefaults,
         currentVersion: String = UpdateController.bundleVersion,
         transport: UpdateTransport = .live,
         downloadsDirectory: @escaping () -> URL? = {
             FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
         },
         openFile: @escaping (URL) -> Void = { url in _ = NSWorkspace.shared.open(url) }) {
        self.currentVersion = currentVersion
        self.preferences = UpdatePreferences(defaults: defaults)
        self.transport = transport
        self.downloadsDirectory = downloadsDirectory
        self.openFile = openFile
        self.lastChecked = preferences.lastCheck
    }

    // MARK: Checking

    /// Asks GitHub for the latest release. An automatic check returns `.notDue` without any request
    /// when it is turned off or ran in the last 24 hours, and never requests the card for a skipped
    /// version. A manual check always runs.
    @discardableResult
    func check(_ trigger: Trigger, now: Date = Date()) async -> Outcome {
        if trigger == .automatic && !preferences.isAutomaticCheckDue(now: now) { return .notDue }
        guard !checking else { return .busy }
        checking = true
        defer { checking = false }
        if trigger == .manual { checkStatus = .checking }
        // Recorded before the request, so a failing check still waits a day before the next one.
        preferences.lastCheck = now
        lastChecked = now
        do {
            let data = try await transport.fetch(UpdateRequests.latestRelease)
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            guard let info = UpdateDecision.update(from: release, currentVersion: currentVersion) else {
                checkStatus = .upToDate
                if !phase.isBusy {
                    available = nil
                    cardRequested = false
                    phase = .idle
                }
                return .upToDate
            }
            checkStatus = .available(info.version)
            if !phase.isBusy && available != info {
                available = info
                phase = .idle
            }
            if trigger == .automatic && preferences.skippedVersion == info.version {
                return .skipped(info)
            }
            cardRequested = true
            return .available(info)
        } catch {
            let message = UpdateError.message(for: error)
            checkStatus = .failed(message)
            return .failed(message)
        }
    }

    // MARK: Card actions

    /// Shows the card again for the update already found (Settings › Show Update).
    func showCard() {
        if available != nil { cardRequested = true }
    }

    /// Hides the card for now. The next automatic check (a day later) offers it again.
    func later() {
        guard !phase.isBusy else { return }
        cardRequested = false
        if case .failed = phase { phase = .idle }
        if case .opened = phase { phase = .idle }
    }

    /// Never offers this version automatically again. Manual checks still show it.
    func skipThisVersion() {
        guard !phase.isBusy else { return }
        if let info = available { preferences.skippedVersion = info.version }
        cardRequested = false
        phase = .idle
    }

    /// Downloads the disk image to Downloads, checks it and opens it.
    func download() {
        guard let info = available, !phase.isBusy else { return }
        phase = .downloading(0)
        downloadTask = Task { [weak self] in
            await self?.runDownload(info)
        }
    }

    func retry() {
        guard !phase.isBusy else { return }
        phase = .idle
        download()
    }

    /// Stops the download. A partly downloaded file is removed.
    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        phase = .idle
    }

    /// A cancelled run leaves `phase` alone: `cancelDownload()` already reset it, and a new
    /// download may have started since.
    private func runDownload(_ info: UpdateInfo) async {
        guard let dmg = info.dmg, let checksumAsset = info.checksum else {
            phase = .failed(UpdateError.message(for: UpdateError.noDownload))
            return
        }
        guard let directory = downloadsDirectory() else {
            phase = .failed(UpdateError.message(for: UpdateError.noDownloadsFolder))
            return
        }
        do {
            let checksumRequest = UpdateRequests.request(checksumAsset.browserDownloadURL, accept: "*/*")
            let checksumData = try await transport.fetch(checksumRequest)
            guard let expected = UpdateChecksum.parse(checksumData) else { throw UpdateError.malformedChecksum }
            try Task.checkCancellation()

            let imageRequest = UpdateRequests.request(dmg.browserDownloadURL, accept: "application/octet-stream")
            let file = try await transport.download(imageRequest, Int64(dmg.size)) { @Sendable [weak self] fraction in
                Task { @MainActor in self?.reportProgress(fraction) }
            }
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: file)
                throw CancellationError()
            }

            phase = .verifying
            let name = dmg.name
            let placed = try await Task.detached(priority: .userInitiated) {
                try UpdateInstaller.place(file, named: name, in: directory, expectedSHA256: expected)
            }.value
            // Cancelled while checking: keep the verified file in Downloads, but don't open it.
            guard !Task.isCancelled else { return }

            phase = .opening
            openFile(placed)
            // Long enough to read "Opening the installer…" while Finder mounts the image.
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            phase = .opened(placed)
        } catch {
            guard !Self.isCancellation(error), !Task.isCancelled else { return }
            phase = .failed(UpdateError.message(for: error))
        }
    }

    private func reportProgress(_ fraction: Double) {
        guard case .downloading(let current) = phase else { return }
        let clamped = min(1, max(0, fraction))
        if clamped - current >= 0.01 || (clamped >= 1 && current < 1) {
            phase = .downloading(clamped)
        }
    }

    nonisolated static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let error = error as? URLError, error.code == .cancelled { return true }
        return false
    }
}
