import SwiftUI

/// Summarise This Page, floating over the page like the command bar. Non-modal: the page stays usable.
/// Everything the model wrote is shown as plain text, never rendered as markup or links.
struct SummaryPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var summarizer: PageSummarizer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Rectangle().fill(DS.Palette.hairline).frame(height: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Spacing.md) {
                    if let page = summarizer.page {
                        Text(verbatim: page.title.isEmpty ? (page.url.host() ?? page.url.absoluteString) : page.title)
                            .font(DS.Font.secondary)
                            .foregroundStyle(DS.Palette.textSecondary)
                            .lineLimit(2)
                    }
                    content
                }
                .padding(DS.Spacing.md)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 420)
            .fixedSize(horizontal: false, vertical: true)
            if case .done = summarizer.phase {
                Rectangle().fill(DS.Palette.hairline).frame(height: 0.5)
                actions
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Page summary")
        .accessibilityIdentifier("summary-panel")
    }

    private var header: some View {
        HStack(spacing: DS.Spacing.xs) {
            Image(systemName: "list.bullet.rectangle")
                .font(.system(size: DS.Icon.inline, weight: .medium))
                .foregroundStyle(DS.Palette.textSecondary)
            Text("Summary")
                .font(DS.Font.rowEmphasized)
                .foregroundStyle(DS.Palette.textPrimary)
            Spacer()
            Button {
                state.closeSummaryPanel()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(DS.Palette.textSecondary)
            .help("Close  ⌥⌘S")
            .accessibilityLabel("Close summary")
        }
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: 40)
    }

    @ViewBuilder
    private var content: some View {
        switch summarizer.phase {
        case .idle:
            Text("Summarise a page with ⌥⌘S.")
                .font(DS.Font.body)
                .foregroundStyle(DS.Palette.textSecondary)
        case .loading:
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(spacing: DS.Spacing.xs) {
                    ProgressView().controlSize(.small)
                    Text(loadingText)
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
                Button("Cancel") { summarizer.cancel() }
                    .controlSize(.small)
                    .accessibilityIdentifier("summary-cancel")
            }
            .accessibilityIdentifier("summary-loading")
        case .done(let entry):
            ModelChip(text: SummaryModelLabel.text(model: entry.model, isLocal: entry.isLocal, remoteHost: entry.remoteHost),
                      isLocal: entry.isLocal)
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                ForEach(Array(entry.points.enumerated()), id: \.offset) { _, point in
                    HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                        Text(verbatim: "•")
                            .foregroundStyle(DS.Palette.textTertiary)
                        Text(verbatim: point)
                            .font(DS.Font.body)
                            .foregroundStyle(DS.Palette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            .accessibilityIdentifier("summary-points")
            Text("Summaries can miss things. Check the page for anything important.")
                .font(DS.Font.secondary)
                .foregroundStyle(DS.Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        case .failed(let error):
            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text(error.title)
                    .font(DS.Font.rowEmphasized)
                    .foregroundStyle(DS.Palette.textPrimary)
                Text(verbatim: error.message)
                    .font(DS.Font.body)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                HStack(spacing: DS.Spacing.xs) {
                    if error.opensSettings {
                        SettingsLink { Text("Summary Settings…") }
                    }
                    if error != .noPageText {
                        Button("Try Again") { state.regenerateSummary() }
                    }
                }
                .controlSize(.small)
                .padding(.top, DS.Spacing.xxs)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("summary-error")
        }
    }

    /// Names where the page text is going while it waits.
    private var loadingText: String {
        switch summarizer.currentRoute {
        case .cloud:
            return "Asking Anthropic…"
        case .local, .cloudKeyMissing:
            let ollama = summarizer.settings.ollamaBaseURL
            return OllamaProvider.isLoopback(ollama) ? "Summarising on this Mac…" : "Summarising on \(ollama.host() ?? "another computer")…"
        }
    }

    private var actions: some View {
        HStack(spacing: DS.Spacing.xs) {
            Button("Copy") { state.copySummary() }
                .help("Copy the three points")
            Button("Save as Note") { state.saveSummaryAsNote() }
                .help("Save the points as a note on this page")
            Spacer()
            Button {
                state.regenerateSummary()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .help("Regenerate")
            .accessibilityLabel("Regenerate")
        }
        .controlSize(.small)
        .padding(.horizontal, DS.Spacing.sm)
        .frame(height: 40)
    }
}

/// "Llama 3.2 · on this Mac" or "claude-haiku-5-5 · Anthropic".
private struct ModelChip: View {
    let text: String
    let isLocal: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: isLocal ? "laptopcomputer" : "cloud")
                .font(.system(size: DS.Icon.micro + 1, weight: .semibold))
            Text(verbatim: text)
                .font(DS.Font.secondary.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(DS.Palette.textSecondary)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(DS.Palette.fill))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("summary-model")
    }
}
