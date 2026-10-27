import SwiftUI

/// "Save password for example.com?" after a sign-in. Floats over the page's top-right corner
/// and stays until answered, also across the page load that follows the sign-in.
struct PasswordPromptCard: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        if let prompt = tab.passwordPrompt {
            VStack(alignment: .leading, spacing: DS.Spacing.sm) {
                HStack(alignment: .top, spacing: DS.Spacing.sm) {
                    Image(systemName: "key.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22, height: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(prompt.isUpdate ? "Update saved password?" : "Save password?")
                            .font(DS.Font.rowEmphasized)
                            .foregroundStyle(DS.Palette.textPrimary)
                        Text(prompt.host)
                            .font(DS.Font.secondary)
                            .foregroundStyle(DS.Palette.textSecondary)
                    }
                    Spacer(minLength: 0)
                }

                VStack(spacing: 0) {
                    TextField("Username", text: Binding(
                        get: { tab.passwordPrompt?.username ?? "" },
                        set: { tab.passwordPrompt?.username = $0 }
                    ))
                    .textFieldStyle(.plain)
                    .disabled(prompt.isUpdate)
                    .padding(.horizontal, DS.Spacing.xs)
                    .frame(height: 26)
                    Rectangle().fill(DS.Palette.hairline).frame(height: 0.5)
                    Text(String(repeating: "•", count: min(prompt.password.count, 16)))
                        .foregroundStyle(DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, DS.Spacing.xs)
                        .frame(height: 26)
                }
                .font(DS.Font.body)
                .background(DS.Palette.fill, in: RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous))

                HStack(spacing: DS.Spacing.xs) {
                    Menu("Not Now") {
                        Button("Never for This Website") {
                            state.passwords.neverSave(for: prompt.host)
                            dismiss()
                        }
                    } primaryAction: {
                        dismiss()
                    }
                    .menuStyle(.button)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    Spacer()
                    Button(prompt.isUpdate ? "Update" : "Save") {
                        if let current = tab.passwordPrompt { state.passwords.save(current) }
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                Text("Saved to your login Keychain. ArcX offers it when you next sign in.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(DS.Palette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Spacing.sm)
            .frame(width: 280)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                    .strokeBorder(DS.Palette.hairline, lineWidth: 0.5)
            )
            .shadow(color: DS.Palette.shadow, radius: 18, y: 6)
            .padding(DS.Spacing.sm)
            .id(prompt.id)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func dismiss() {
        withAnimation(DS.Motion.quick) { tab.passwordPrompt = nil }
    }
}
