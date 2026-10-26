import SwiftUI
import AppKit

/// True inside the docked sidebar, where "Change Icon…" opens as a popover on the tab row.
/// Elsewhere (hidden or overlay sidebar) the picker opens as a sheet on the window.
private struct AnchorsIconPickerKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var anchorsIconPicker: Bool {
        get { self[AnchorsIconPickerKey.self] }
        set { self[AnchorsIconPickerKey.self] = newValue }
    }
}

/// Curated SF Symbols for tab icons, grouped loosely by topic. Keywords feed the search field.
enum TabIconCatalog {
    struct Entry: Identifiable {
        let symbol: String
        let keywords: String
        var id: String { symbol }
    }

    static let entries: [Entry] = [
        // Work
        Entry(symbol: "briefcase.fill", keywords: "work job office"),
        Entry(symbol: "building.2.fill", keywords: "work company office city"),
        Entry(symbol: "doc.text.fill", keywords: "work document file notes"),
        Entry(symbol: "folder.fill", keywords: "work files drive"),
        Entry(symbol: "calendar", keywords: "work schedule date meeting"),
        Entry(symbol: "chart.bar.fill", keywords: "work stats analytics finance"),
        Entry(symbol: "envelope.fill", keywords: "work mail email inbox"),
        Entry(symbol: "checklist", keywords: "work todo tasks list"),
        // School
        Entry(symbol: "graduationcap.fill", keywords: "school university study"),
        Entry(symbol: "book.fill", keywords: "school read study"),
        Entry(symbol: "books.vertical.fill", keywords: "school library read"),
        Entry(symbol: "pencil", keywords: "school write edit"),
        Entry(symbol: "backpack.fill", keywords: "school bag"),
        Entry(symbol: "function", keywords: "school math"),
        Entry(symbol: "atom", keywords: "school science physics"),
        Entry(symbol: "lightbulb.fill", keywords: "school idea learn"),
        // Social
        Entry(symbol: "person.fill", keywords: "social profile account"),
        Entry(symbol: "person.2.fill", keywords: "social people friends team"),
        Entry(symbol: "bubble.left.and.bubble.right.fill", keywords: "social chat messages forum"),
        Entry(symbol: "message.fill", keywords: "social chat text"),
        Entry(symbol: "phone.fill", keywords: "social call"),
        Entry(symbol: "video.fill", keywords: "social call meeting camera"),
        Entry(symbol: "heart.fill", keywords: "social love like favorite"),
        Entry(symbol: "at", keywords: "social mention email"),
        // Media
        Entry(symbol: "play.rectangle.fill", keywords: "media video watch stream"),
        Entry(symbol: "music.note", keywords: "media music audio song"),
        Entry(symbol: "headphones", keywords: "media music podcast audio"),
        Entry(symbol: "film.fill", keywords: "media movie cinema"),
        Entry(symbol: "tv.fill", keywords: "media television stream"),
        Entry(symbol: "camera.fill", keywords: "media photo"),
        Entry(symbol: "photo.fill", keywords: "media image picture gallery"),
        Entry(symbol: "gamecontroller.fill", keywords: "media games play"),
        Entry(symbol: "newspaper.fill", keywords: "media news read"),
        // Dev
        Entry(symbol: "terminal.fill", keywords: "dev code shell console"),
        Entry(symbol: "chevron.left.forwardslash.chevron.right", keywords: "dev code html"),
        Entry(symbol: "curlybraces", keywords: "dev code json"),
        Entry(symbol: "hammer.fill", keywords: "dev build tools"),
        Entry(symbol: "ladybug.fill", keywords: "dev bug debug issue"),
        Entry(symbol: "server.rack", keywords: "dev server hosting"),
        Entry(symbol: "cpu.fill", keywords: "dev hardware chip"),
        Entry(symbol: "cloud.fill", keywords: "dev cloud storage weather"),
        // Shopping
        Entry(symbol: "cart.fill", keywords: "shopping store buy"),
        Entry(symbol: "bag.fill", keywords: "shopping store"),
        Entry(symbol: "creditcard.fill", keywords: "shopping pay bank finance"),
        Entry(symbol: "gift.fill", keywords: "shopping present wishlist"),
        Entry(symbol: "tag.fill", keywords: "shopping price deal sale"),
        Entry(symbol: "shippingbox.fill", keywords: "shopping package delivery order"),
        // Travel
        Entry(symbol: "airplane", keywords: "travel flight trip"),
        Entry(symbol: "car.fill", keywords: "travel drive"),
        Entry(symbol: "tram.fill", keywords: "travel train transit"),
        Entry(symbol: "map.fill", keywords: "travel maps directions"),
        Entry(symbol: "mappin.and.ellipse", keywords: "travel location place"),
        Entry(symbol: "suitcase.fill", keywords: "travel trip luggage"),
        Entry(symbol: "bed.double.fill", keywords: "travel hotel stay"),
        Entry(symbol: "globe.europe.africa.fill", keywords: "travel world web"),
        // Everyday
        Entry(symbol: "house.fill", keywords: "home"),
        Entry(symbol: "star.fill", keywords: "favorite important"),
        Entry(symbol: "bolt.fill", keywords: "fast energy power"),
        Entry(symbol: "flame.fill", keywords: "hot trending fire"),
        Entry(symbol: "leaf.fill", keywords: "nature health"),
        Entry(symbol: "fork.knife", keywords: "food recipes restaurant"),
        Entry(symbol: "cup.and.saucer.fill", keywords: "coffee cafe"),
        Entry(symbol: "dumbbell.fill", keywords: "fitness gym sport"),
        Entry(symbol: "pawprint.fill", keywords: "pets animals"),
        Entry(symbol: "sparkles", keywords: "ai magic new"),
    ]
}

/// Compact picker for a tab's custom icon: SF Symbols with a tint, any emoji via the
/// system Character Viewer, or back to the website's favicon. Changes apply immediately.
struct TabIconPicker: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    @State private var query = ""
    @State private var emoji: String
    @State private var tint: String?
    @FocusState private var emojiFocused: Bool

    private let columns = Array(repeating: GridItem(.fixed(30), spacing: DS.Spacing.xxs), count: 8)

    init(tab: BrowserTab) {
        self.tab = tab
        let current = tab.customIcon ?? ""
        _emoji = State(initialValue: current.isEmpty || SpaceIcon.isSymbol(current) ? "" : current)
        _tint = State(initialValue: tab.customIconColor)
    }

    private var currentSymbol: String? {
        guard let icon = tab.customIcon, SpaceIcon.isSymbol(icon) else { return nil }
        return icon
    }

    private var symbols: [String] {
        let available = TabIconCatalog.entries.filter { SpaceIcon.isSymbol($0.symbol) }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return available.map(\.symbol) }
        var result = available
            .filter { $0.symbol.contains(needle) || $0.keywords.contains(needle) }
            .map(\.symbol)
        // Any other SF Symbol can be used by typing its exact name.
        if !result.contains(needle), SpaceIcon.isSymbol(needle) {
            result.insert(needle, at: 0)
        }
        return result
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            header
            searchField
            symbolGrid
            tintSwatches
            Rectangle()
                .fill(DS.Palette.hairline)
                .frame(height: 0.5)
            footer
        }
        .padding(DS.Spacing.md)
        .frame(width: 312)
    }

    // MARK: Sections

    private var header: some View {
        HStack(spacing: DS.Spacing.xs) {
            TabIconView(tab: tab, size: 22)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous)
                        .fill(DS.Palette.fill)
                )
            Text(tab.displayTitle)
                .font(DS.Font.rowEmphasized)
                .foregroundStyle(DS.Palette.textPrimary)
                .lineLimit(1)
            Spacer(minLength: DS.Spacing.xxs)
            TextField("😀", text: $emoji)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .multilineTextAlignment(.center)
                .focused($emojiFocused)
                .frame(width: 30, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .fill(DS.Palette.fill)
                )
                .help("Type or pick an emoji")
            Button {
                emojiFocused = true
                // Let the field become first responder so the palette inserts into it.
                DispatchQueue.main.async { NSApp.orderFrontCharacterPalette(nil) }
            } label: {
                Label("Emoji", systemImage: "face.smiling")
                    .font(DS.Font.secondary)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Choose an emoji  ⌃⌘Space")
        }
        .onChange(of: emoji) { _, newValue in
            applyEmoji(newValue)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(DS.Palette.textTertiary)
            TextField("Search symbols", text: $query)
                .textFieldStyle(.plain)
                .font(DS.Font.body)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(DS.Palette.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, DS.Spacing.xs)
        .frame(height: 28)
        .background(
            RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                .fill(DS.Palette.fill)
        )
    }

    private var symbolGrid: some View {
        let items = symbols
        let tintColor = tint.flatMap { Color(hex: $0) } ?? DS.Palette.textSecondary
        return ScrollView(.vertical, showsIndicators: false) {
            if items.isEmpty {
                Text("No matching symbols")
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textTertiary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, DS.Spacing.lg)
            } else {
                LazyVGrid(columns: columns, spacing: DS.Spacing.xxs) {
                    ForEach(items, id: \.self) { symbol in
                        SymbolCell(symbol: symbol, color: tintColor, isSelected: symbol == currentSymbol) {
                            emoji = ""
                            state.setCustomIcon(symbol, color: tint, for: tab)
                        }
                    }
                }
            }
        }
        .frame(height: 30 * 5 + DS.Spacing.xxs * 4)
    }

    private var tintSwatches: some View {
        HStack(spacing: DS.Spacing.xs) {
            SwatchButton(color: DS.Palette.textSecondary, isSelected: tint == nil, help: "Default") {
                selectTint(nil)
            }
            ForEach(Space.palette, id: \.self) { hex in
                SwatchButton(color: Color(hex: hex) ?? .gray, isSelected: tint == hex, help: hex) {
                    selectTint(hex)
                }
            }
        }
        .opacity(tab.customIcon == nil || currentSymbol != nil ? 1 : 0.5)
        .help("Symbol color")
    }

    private var footer: some View {
        HStack {
            Button("Reset to Website Icon") {
                emoji = ""
                state.setCustomIcon(nil, color: nil, for: tab)
            }
            .disabled(tab.customIcon == nil)
            Spacer()
            Button("Done") { state.hideIconPicker() }
                .keyboardShortcut(.defaultAction)
        }
        .controlSize(.small)
    }

    // MARK: Actions

    private func selectTint(_ hex: String?) {
        tint = hex
        if let symbol = currentSymbol {
            state.setCustomIcon(symbol, color: hex, for: tab)
        }
    }

    /// Keeps only the first grapheme (one emoji, flags and skin tones included).
    private func applyEmoji(_ text: String) {
        guard let first = text.first(where: { !$0.isWhitespace }) else { return }
        let grapheme = String(first)
        if text != grapheme {
            emoji = grapheme
            return
        }
        guard tab.customIcon != grapheme else { return }
        state.setCustomIcon(grapheme, color: nil, for: tab)
    }
}

private struct SymbolCell: View {
    let symbol: String
    let color: Color
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .fill(isSelected ? DS.Palette.itemSelected : (hovering ? DS.Palette.itemHover : Color.clear))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                        .strokeBorder(isSelected ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(symbol)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.quick, value: isSelected)
    }
}

private struct SwatchButton: View {
    let color: Color
    let isSelected: Bool
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color)
                .frame(width: 18, height: 18)
                .padding(2)
                .overlay(Circle().strokeBorder(isSelected ? DS.Palette.textPrimary : Color.clear, lineWidth: 1.5))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
        .animation(DS.Motion.quick, value: isSelected)
    }
}
