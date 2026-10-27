import SwiftUI
import AppKit

/// ArcX design tokens. Every spacing, radius, type style, color layer and motion curve
/// used by the UI comes from here so the interface stays consistent.
enum DS {
    /// 4-pt spacing scale.
    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 32
        static let xxxl: CGFloat = 40
    }

    /// Corner radii communicate hierarchy: controls < items < panels < floating surfaces.
    /// Nested shapes step down by about the inset between them (panel 12 → row 8 → control 6).
    enum Radius {
        static let control: CGFloat = 6
        static let item: CGFloat = 8
        static let panel: CGFloat = 12
        static let floating: CGFloat = 16
    }

    /// Glyph point sizes, chosen by role rather than container so symbols that share a row
    /// have the same optical weight. Favicons are sized separately (`Sidebar.favicon`).
    enum Icon {
        /// Navigation, sidebar toggle, Library, space bar, "+" — every 28pt toolbar button.
        static let toolbar: CGFloat = 13
        /// Leading symbols in rows (New Tab, folders) and the buttons inside the address pill.
        static let inline: CGFloat = 12
        /// Disclosure chevrons and status marks next to text.
        static let micro: CGFloat = 9
    }

    /// Sidebar layout tokens. Every row (pinned, open, folder, New Tab) shares one height
    /// and one gap so the list reads as a single continuous column.
    enum Sidebar {
        /// User-adjustable width (drag the sidebar's edge, or Settings › Appearance).
        static let widthKey = "sidebarWidth"
        static let defaultWidth: Double = 264
        static let minWidth: Double = 200
        static let maxWidth: Double = 420
        static let rowHeight: CGFloat = 36
        static let rowSpacing: CGFloat = 2
        /// The one gap between sidebar blocks and the horizontal inset of their contents.
        static let gap: CGFloat = 10
        static let rowPadding: CGFloat = 10
        static let rowRadius: CGFloat = Radius.item
        static let pillHeight: CGFloat = 34
        static let pillRadius: CGFloat = 10
        static let tileHeight: CGFloat = 44
        static let tileRadius: CGFloat = 10
        static let tileColumns = 2
        /// Favorites past this height scroll instead of squeezing the tab list out of the
        /// sidebar. The limit follows the window (see `favoritesLimit`), so a short window keeps
        /// room for Pinned and Today.
        static let favoritesMinHeight: CGFloat = 96
        static let favoritesMaxHeight: CGFloat = 134

        static func favoritesLimit(forSidebarHeight height: CGFloat) -> CGFloat {
            min(favoritesMaxHeight, max(favoritesMinHeight, height * 0.24))
        }
        static let favicon: CGFloat = 16
        static let tileFavicon: CGFloat = 20
        /// Square hit area and hover plate for every toolbar button.
        static let iconButton: CGFloat = 28
        /// Buttons inside the address pill: pill height minus a 4pt inset on each side.
        static let pillButton: CGFloat = 26
    }

    enum Font {
        static let largeTitle = SwiftUI.Font.system(size: 30, weight: .semibold)
        static let title = SwiftUI.Font.system(size: 17, weight: .medium)
        static let sectionHeader = SwiftUI.Font.system(size: 11, weight: .semibold)
        static let row = SwiftUI.Font.system(size: 13)
        static let rowEmphasized = SwiftUI.Font.system(size: 13, weight: .medium)
        static let body = SwiftUI.Font.system(size: 13)
        static let secondary = SwiftUI.Font.system(size: 11.5)
        static let input = SwiftUI.Font.system(size: 19)
        static let shortcut = SwiftUI.Font.system(size: 11, weight: .medium).monospaced()

        // Sidebar: one system sans, three weights, never uppercase or tracked.
        static let tabTitle = SwiftUI.Font.system(size: 13, weight: .regular)
        static let tabTitleSelected = SwiftUI.Font.system(size: 13, weight: .medium)
        static let spaceHeader = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let address = SwiftUI.Font.system(size: 13, weight: .medium)
        static let sidebarSecondary = SwiftUI.Font.system(size: 12, weight: .regular)
        static let sidebarAction = SwiftUI.Font.system(size: 11.5, weight: .regular)
    }

    /// Layered neutrals. Dark mode is designed, not inverted: no pure black, and each layer
    /// (background → sidebar → content → floating → active item) is a step lighter.
    enum Palette {
        static let content = dynamic(light: NSColor(white: 1.0, alpha: 1), dark: NSColor(white: 0.135, alpha: 1))
        static let floating = dynamic(light: NSColor(white: 0.995, alpha: 0.92), dark: NSColor(white: 0.17, alpha: 0.92))
        static let textPrimary = dynamic(light: NSColor(white: 0.12, alpha: 1), dark: NSColor(white: 0.93, alpha: 1))
        /// Unselected sidebar rows: clearly readable, one step quieter than the selected row.
        static let rowText = dynamic(light: NSColor(white: 0.22, alpha: 1), dark: NSColor(white: 0.84, alpha: 1))
        // Secondary ≈ 6:1 and tertiary ≈ 4:1 against the content surface; the old values were
        // 5:1 and 2.9:1, which is why hints and shortcuts looked washed out.
        static let textSecondary = dynamic(light: NSColor(white: 0.38, alpha: 1), dark: NSColor(white: 0.66, alpha: 1))
        static let textTertiary = dynamic(light: NSColor(white: 0.50, alpha: 1), dark: NSColor(white: 0.55, alpha: 1))
        static let itemSelected = dynamic(light: NSColor(white: 0, alpha: 0.075), dark: NSColor(white: 1, alpha: 0.10))
        static let itemHover = dynamic(light: NSColor(white: 0, alpha: 0.04), dark: NSColor(white: 1, alpha: 0.055))
        static let fill = dynamic(light: NSColor(white: 0, alpha: 0.05), dark: NSColor(white: 1, alpha: 0.07))
        static let hairline = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 1, alpha: 0.08))
        static let shadow = dynamic(light: NSColor(white: 0, alpha: 0.08), dark: NSColor(white: 0, alpha: 0.35))

        // Sidebar surfaces are translucent white so the space tint shows through them.
        static let sidebarPill = dynamic(light: NSColor(white: 1, alpha: 0.42), dark: NSColor(white: 1, alpha: 0.09))
        static let sidebarTile = dynamic(light: NSColor(white: 1, alpha: 0.34), dark: NSColor(white: 1, alpha: 0.07))
        static let sidebarTileHover = dynamic(light: NSColor(white: 1, alpha: 0.50), dark: NSColor(white: 1, alpha: 0.11))
        static let sidebarActive = dynamic(light: NSColor(white: 1, alpha: 0.72), dark: NSColor(white: 1, alpha: 0.14))
        static let sidebarHover = dynamic(light: NSColor(white: 1, alpha: 0.28), dark: NSColor(white: 1, alpha: 0.06))
        /// Hairline around the sidebar item that matches the current page (the active favorite).
        static let selectionRing = dynamic(light: NSColor(white: 0, alpha: 0.28), dark: NSColor(white: 1, alpha: 0.34))
        static let sidebarDivider = dynamic(light: NSColor(white: 0, alpha: 0.09), dark: NSColor(white: 1, alpha: 0.09))
        /// Placeholder text in the URL pill: readable, not "disabled" gray.
        static let placeholder = dynamic(light: NSColor(white: 0.30, alpha: 1), dark: NSColor(white: 0.74, alpha: 1))
        /// Disabled controls are dimmed to this color, not faded with extra opacity.
        static let iconDisabled = dynamic(light: NSColor(white: 0.66, alpha: 1), dark: NSColor(white: 0.40, alpha: 1))
        static let notification = Color(red: 0.96, green: 0.27, blue: 0.27)

        private static func dynamic(light: NSColor, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            })
        }
    }

    /// Space theme: the space color washes the whole sidebar as a soft vertical gradient.
    enum Tint {
        static let topLight: Double = 0.28
        static let bottomLight: Double = 0.14
        static let topDark: Double = 0.40
        static let bottomDark: Double = 0.20
        /// Softens bright palette colors slightly while keeping them recognisably the space's color.
        static let saturation: Double = 0.95
        /// Darkening wash at the bottom in dark mode (navy depth instead of flat color).
        static let shadeDark: Double = 0.22
    }

    /// Short, system-like motion. Nothing loops; nothing runs while idle.
    enum Motion {
        static let hover = Animation.easeOut(duration: 0.12)
        static let quick = Animation.easeOut(duration: 0.16)
        static let standard = Animation.spring(response: 0.28, dampingFraction: 0.88)
        static let space = Animation.spring(response: 0.32, dampingFraction: 0.9)
        static let surface = Animation.spring(response: 0.26, dampingFraction: 0.86)
        static let tint = Animation.easeInOut(duration: 0.25)
    }
}

/// Small rounded label for keyboard shortcuts in menus and the command bar.
struct ShortcutHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(DS.Font.shortcut)
            .foregroundStyle(DS.Palette.textTertiary)
    }
}

/// Uppercase section header for the command bar and start page (never used in the sidebar).
struct SectionHeader: View {
    let title: String

    var body: some View {
        Text(title.uppercased())
            .font(DS.Font.sectionHeader)
            .tracking(0.6)
            .foregroundStyle(DS.Palette.textTertiary)
    }
}

/// Centered placeholder for a list or panel with nothing in it: a glyph, what is missing, and
/// (when it helps) what to do about it.
struct EmptyStateView: View {
    let symbol: String
    let title: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: DS.Spacing.xs) {
            Image(systemName: symbol)
                .font(.system(size: 22))
                .foregroundStyle(DS.Palette.textTertiary)
                .padding(.bottom, DS.Spacing.xxs)
            Text(title)
                .font(DS.Font.rowEmphasized)
                .foregroundStyle(DS.Palette.textPrimary)
            if let message {
                Text(message)
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: 280)
        .padding(DS.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Quiet text button for the sidebar's secondary actions (Tidy, Clear): no fill until hovered.
struct SidebarTextButton: View {
    let title: String
    var symbol: String? = nil
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: DS.Icon.micro + 1, weight: .medium))
                }
                Text(title)
            }
            .font(DS.Font.sidebarAction)
            .foregroundStyle(hovering ? DS.Palette.textPrimary : DS.Palette.textSecondary)
            .padding(.horizontal, DS.Spacing.xs)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                    .fill(hovering ? DS.Palette.sidebarHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
    }
}
