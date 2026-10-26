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
    enum Radius {
        static let control: CGFloat = 7
        static let item: CGFloat = 9
        static let panel: CGFloat = 12
        static let floating: CGFloat = 18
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
        static let rowRadius: CGFloat = 10
        static let pillHeight: CGFloat = 34
        static let pillRadius: CGFloat = 11
        static let tileHeight: CGFloat = 54
        static let tileRadius: CGFloat = 14
        static let tileColumns = 2
        static let favicon: CGFloat = 16
        static let tileFavicon: CGFloat = 22
        static let iconButton: CGFloat = 28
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
        static let tabTitle = SwiftUI.Font.system(size: 13, weight: .medium)
        static let spaceHeader = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let address = SwiftUI.Font.system(size: 13, weight: .medium)
        static let sidebarSecondary = SwiftUI.Font.system(size: 12, weight: .regular)
        static let sidebarAction = SwiftUI.Font.system(size: 11.5, weight: .regular)
        static let tileLetter = SwiftUI.Font.system(size: 13, weight: .semibold)
    }

    /// Layered neutrals. Dark mode is designed, not inverted: no pure black, and each layer
    /// (background → sidebar → content → floating → active item) is a step lighter.
    enum Palette {
        static let content = dynamic(light: NSColor(white: 1.0, alpha: 1), dark: NSColor(white: 0.135, alpha: 1))
        static let floating = dynamic(light: NSColor(white: 0.995, alpha: 0.92), dark: NSColor(white: 0.17, alpha: 0.92))
        static let textPrimary = dynamic(light: NSColor(white: 0.12, alpha: 1), dark: NSColor(white: 0.93, alpha: 1))
        static let textSecondary = dynamic(light: NSColor(white: 0.44, alpha: 1), dark: NSColor(white: 0.62, alpha: 1))
        static let textTertiary = dynamic(light: NSColor(white: 0.62, alpha: 1), dark: NSColor(white: 0.45, alpha: 1))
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

    /// Short, system-like motion. Nothing loops; nothing runs while idle.
    /// Space theme: the space color washes the whole sidebar as a soft vertical gradient.
    enum Tint {
        static let topLight: Double = 0.20
        static let bottomLight: Double = 0.08
        static let topDark: Double = 0.34
        static let bottomDark: Double = 0.14
        /// Pulls bright palette colors toward muted, deep tones.
        static let saturation: Double = 0.78
        /// Darkening wash at the bottom in dark mode (navy depth instead of flat color).
        static let shadeDark: Double = 0.22
    }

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
