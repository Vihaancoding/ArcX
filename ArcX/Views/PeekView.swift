import SwiftUI

/// Arc-style Peek: a floating page over the current tab. Click outside, press Esc or ⌘W to
/// dismiss it, or open it as a tab (⌘O) to keep it.
struct PeekOverlay: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        ZStack {
            Color.black.opacity(0.16)
                .contentShape(Rectangle())
                .onTapGesture { state.closePeek() }

            VStack(spacing: 0) {
                header
                Rectangle().fill(DS.Palette.hairline).frame(height: 0.5)
                ZStack(alignment: .top) {
                    WebViewRepresentable(tab: tab)
                    if tab.isLoading {
                        LoadingBar(progress: tab.progress)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    PasswordPromptCard(tab: tab)
                }
            }
            .background(DS.Palette.content)
            .clipShape(RoundedRectangle(cornerRadius: DS.Radius.floating, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.floating, style: .continuous)
                    .strokeBorder(DS.Palette.hairline, lineWidth: 0.5)
            )
            .shadow(color: DS.Palette.shadow, radius: 28, y: 12)
            .padding(.horizontal, DS.Spacing.xxxl)
            .padding(.vertical, DS.Spacing.xl)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    private var header: some View {
        HStack(spacing: DS.Spacing.xs) {
            ToolbarIconButton(systemName: "xmark", help: "Close Peek  Esc") {
                state.closePeek()
            }
            ToolbarIconButton(systemName: "chevron.left", help: "Back") {
                tab.webView?.goBack()
            }
            .disabled(!tab.canGoBack)
            Spacer(minLength: DS.Spacing.xs)
            TabIconView(tab: tab, size: 14)
            VStack(spacing: 0) {
                Text(tab.displayTitle)
                    .font(DS.Font.rowEmphasized)
                    .foregroundStyle(DS.Palette.textPrimary)
                if let host = tab.url?.host() {
                    Text(host)
                        .font(DS.Font.secondary)
                        .foregroundStyle(DS.Palette.textSecondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: DS.Spacing.xs)
            ToolbarIconButton(systemName: "link", help: "Copy Link") {
                if let url = tab.url { copyToPasteboard(url.absoluteString) }
            }
            ToolbarIconButton(systemName: "arrow.up.left.and.arrow.down.right", help: "Open as Tab  ⌘O") {
                state.expandPeek()
            }
        }
        .padding(.horizontal, DS.Spacing.xs)
        .frame(height: 40)
    }
}
