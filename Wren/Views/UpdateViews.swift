import SwiftUI
import AppKit

/// Shows the update card in the bottom-trailing corner once an update is found. It never covers the
/// Welcome Tour or the command bar: the card waits until they close. It doesn't block the page.
struct UpdateCardHost: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var updates: UpdateController

    private var showing: Bool {
        updates.cardRequested && updates.available != nil
            && !state.onboardingVisible && !state.commandBarVisible
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if showing, let info = updates.available {
                UpdateCard(updates: updates, info: info)
                    .padding(DS.Spacing.lg)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .allowsHitTesting(showing)
        .animation(DS.Motion.surface, value: showing)
    }
}

/// "Wren 1.0.2 is available": the first lines of the release notes, then Download, Later and Skip
/// This Version. Download shows progress, then opens the disk image; errors offer Retry.
struct UpdateCard: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var updates: UpdateController
    let info: UpdateInfo

    /// Wren is ad-hoc signed, so Gatekeeper asks again after every install.
    static let notarizationNote = "After installing, macOS may ask you to allow Wren again in System Settings › Privacy & Security › Open Anyway, because Wren isn't notarized."

    private var title: String { "Wren \(info.version) is available" }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            header
            if !info.notes.isEmpty {
                Text(verbatim: info.notes)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .lineLimit(6)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("update-notes")
            }
            Button("Release Notes on GitHub") { openReleasePage() }
                .buttonStyle(.link)
                .font(DS.Font.secondary)
                .accessibilityIdentifier("update-release-page")
            phaseContent
            Text(verbatim: Self.notarizationNote)
                .font(DS.Font.secondary)
                .foregroundStyle(DS.Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("update-footnote")
        }
        .padding(DS.Spacing.lg)
        .frame(width: 340)
        .floatingSurface(shadowRadius: 28)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Software Update")
        .accessibilityIdentifier("update-card")
        .onAppear {
            AccessibilityNotification.Announcement(title).post()
        }
        .onChange(of: updates.phase) { _, phase in
            announce(phase)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Spacing.sm) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.tint)
                .frame(width: 36, height: 36)
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(DS.Palette.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("update-title")
            Spacer(minLength: 0)
            if !updates.phase.isBusy {
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: DS.Icon.inline, weight: .semibold))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(width: DS.Sidebar.pillButton, height: DS.Sidebar.pillButton)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Close (Wren reminds you again later)")
                .accessibilityLabel("Close")
                .accessibilityIdentifier("update-close")
            }
        }
    }

    @ViewBuilder
    private var phaseContent: some View {
        switch updates.phase {
        case .idle:
            choiceButtons
        case .downloading(let fraction):
            progressRow(label: "Downloading… \(Int((fraction * 100).rounded()))%", value: fraction)
        case .verifying:
            progressRow(label: "Checking the download…", value: nil)
        case .opening:
            progressRow(label: "Opening the installer…", value: nil)
        case .installing:
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                ProgressView().progressViewStyle(.linear)
                    .accessibilityLabel("Installing")
                Text("Installing. Wren restarts in a moment…")
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .accessibilityIdentifier("update-status")
            }
        case .opened(let file):
            openedContent(file)
        case .failed(let message):
            failedContent(message)
        }
    }

    private var choiceButtons: some View {
        HStack(spacing: DS.Spacing.xs) {
            Button("Skip This Version") {
                withAnimation(DS.Motion.surface) { updates.skipThisVersion() }
            }
            .help("Don't offer Wren \(info.version) again")
            .accessibilityIdentifier("update-skip")
            Spacer(minLength: 0)
            Button("Later") { dismiss() }
                .accessibilityIdentifier("update-later")
            if updates.canInstallInPlace {
                Button("Update and Restart") { updates.installInPlace() }
                    .buttonStyle(.borderedProminent)
                    .help("Download the update, check its signature, replace Wren in Applications and restart")
                    .accessibilityHint("Downloads the update, checks it, installs it and restarts Wren.")
                    .accessibilityIdentifier("update-install")
            } else if info.canDownload {
                Button("Download") { updates.download() }
                    .buttonStyle(.borderedProminent)
                    .help("Download the disk image to your Downloads folder, check it and open it")
                    .accessibilityHint("Downloads the disk image to your Downloads folder, checks it and opens it.")
                    .accessibilityIdentifier("update-download")
            } else {
                Button("View Release") { openReleasePage() }
                    .buttonStyle(.borderedProminent)
                    .help("This release has no checksum, so Wren opens its page instead of downloading it")
                    .accessibilityIdentifier("update-download")
            }
        }
    }

    private func progressRow(label: String, value: Double?) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.xs) {
            Group {
                if let value {
                    ProgressView(value: value)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                }
            }
            .accessibilityLabel("Download progress")
            .accessibilityIdentifier("update-progress")
            HStack(spacing: DS.Spacing.xs) {
                Text(verbatim: label)
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .monospacedDigit()
                    .accessibilityIdentifier("update-status")
                Spacer(minLength: 0)
                Button("Cancel") { updates.cancelDownload() }
                    .accessibilityIdentifier("update-cancel")
            }
        }
    }

    private func openedContent(_ file: URL) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: DS.Icon.inline + 1, weight: .medium))
                    .foregroundStyle(Color.green)
                    .accessibilityHidden(true)
                Text("The installer is open. Quit Wren, then drag the new Wren to Applications and replace the old one.")
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("update-status")
            }
            HStack(spacing: DS.Spacing.xs) {
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                }
                .accessibilityIdentifier("update-show-in-finder")
                Spacer(minLength: 0)
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("update-done")
            }
        }
    }

    private func failedContent(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: DS.Icon.inline + 1, weight: .medium))
                    .foregroundStyle(Color.orange)
                    .accessibilityHidden(true)
                Text(verbatim: message)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Palette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("update-error")
            }
            HStack(spacing: DS.Spacing.xs) {
                Spacer(minLength: 0)
                Button("Later") { dismiss() }
                    .accessibilityIdentifier("update-later")
                Button("Retry") { updates.retry() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("update-retry")
            }
        }
    }

    private func dismiss() {
        withAnimation(DS.Motion.surface) { updates.later() }
    }

    private func openReleasePage() {
        _ = state.newTab(url: info.releaseURL)
    }

    /// The card changes in place, so tell VoiceOver what happened.
    private func announce(_ phase: UpdateController.Phase) {
        let text: String?
        switch phase {
        case .verifying: text = "Download finished. Checking it."
        case .opening: text = "Opening the installer."
        case .installing: text = "Installing the update. Wren will restart."
        case .opened: text = "The installer is open."
        case .failed(let message): text = message
        case .idle, .downloading: text = nil
        }
        if let text {
            AccessibilityNotification.Announcement(text).post()
        }
    }
}

/// Settings › General › Updates.
struct UpdateSettingsSection: View {
    @ObservedObject var updates: UpdateController
    @AppStorage(UpdatePreferences.automaticKey, store: BrowserState.preferences) private var automatic = true

    static let privacyNote = "Wren contacts GitHub (api.github.com) to look for a newer version. It sends no personal information."

    private var isChecking: Bool { updates.checkStatus == .checking }

    private var hasUpdate: Bool {
        if case .available = updates.checkStatus { return updates.available != nil }
        return false
    }

    private var statusText: String? {
        switch updates.checkStatus {
        case .idle: return nil
        case .checking: return "Checking…"
        case .upToDate: return "You're up to date"
        case .available(let version): return "Version \(version) is available"
        case .failed(let message): return "Couldn't check: \(message)"
        }
    }

    var body: some View {
        Section("Updates") {
            Toggle("Check for updates automatically", isOn: $automatic)
                .accessibilityIdentifier("settings-update-automatic")
            LabeledContent("Current version", value: updates.currentVersion)
            HStack(spacing: DS.Spacing.xs) {
                Button(isChecking ? "Checking…" : "Check Now") {
                    Task { await updates.check(.manual) }
                }
                .disabled(isChecking)
                .accessibilityIdentifier("settings-update-check")
                if hasUpdate {
                    Button("Show Update") { updates.showCard() }
                        .accessibilityIdentifier("settings-update-show")
                }
                Spacer(minLength: 0)
            }
            if let statusText {
                Text(verbatim: statusText)
                    .font(.callout)
                    .accessibilityIdentifier("settings-update-status")
            }
            if let last = updates.lastChecked {
                Text("Last checked \(last.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings-update-last-checked")
            }
            Text(verbatim: Self.privacyNote)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(updates.canInstallInPlaceOnThisMac
                 ? "Updates install with one click: Wren downloads the new version, checks its signature, replaces itself in Applications and restarts. Automatic checks run at most once a day."
                 : "Wren downloads the disk image to your Downloads folder, checks it against its published checksum and opens it; then you drag Wren to Applications. Automatic checks run at most once a day.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
