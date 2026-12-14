import SwiftUI

/// What a new private tab shows until you go somewhere: what ArcX does not keep, and, plainly,
/// who can still see what you do.
struct PrivateStartPage: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab
    @State private var query = ""
    @FocusState private var focused: Bool

    static let notSaved = [
        "History, and the Archive or reopen list for these tabs",
        "Cookies, sign-ins and website data, erased when the last private tab closes or ArcX quits",
        "Screen Time per-site time, saved passwords and favicons",
    ]

    static let stillVisible = "The sites you visit, your network provider, and your employer or school can still see your activity. Files you download and bookmarks you add are kept."

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Spacing.lg) {
                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "eyeglasses")
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(DS.Palette.privateTint)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(DS.Palette.privateWash))
                    Text("You're browsing privately")
                        .font(DS.Font.largeTitle)
                        .foregroundStyle(DS.Palette.textPrimary)
                }

                HStack(spacing: DS.Spacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14))
                        .foregroundStyle(DS.Palette.textTertiary)
                    TextField("Search \(SearchEngine.current.name) or enter website", text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .focused($focused)
                        .onSubmit(open)
                        .accessibilityIdentifier("private-start-field")
                }
                .padding(.horizontal, DS.Spacing.md)
                .frame(height: 46)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                        .fill(DS.Palette.fill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.panel, style: .continuous)
                        .strokeBorder(focused ? DS.Palette.privateTint.opacity(0.5) : DS.Palette.hairline,
                                      lineWidth: focused ? 1 : 0.5)
                )

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("Not saved on this Mac")
                        .font(DS.Font.rowEmphasized)
                        .foregroundStyle(DS.Palette.textPrimary)
                    ForEach(Self.notSaved, id: \.self) { line in
                        HStack(alignment: .firstTextBaseline, spacing: DS.Spacing.xs) {
                            Image(systemName: "checkmark")
                                .font(.system(size: DS.Icon.micro, weight: .bold))
                                .foregroundStyle(DS.Palette.privateTint)
                            Text(line)
                                .font(DS.Font.body)
                                .foregroundStyle(DS.Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                    Text("Not hidden")
                        .font(DS.Font.rowEmphasized)
                        .foregroundStyle(DS.Palette.textPrimary)
                    Text(Self.stillVisible)
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 520, alignment: .leading)
            .padding(DS.Spacing.xxl)
            .frame(maxWidth: .infinity)
        }
        .background(DS.Palette.content)
        .onAppear { focused = true }
        .accessibilityIdentifier("private-start-page")
    }

    private func open() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        state.load(URLParser.destination(for: trimmed), in: tab)
        query = ""
    }
}
