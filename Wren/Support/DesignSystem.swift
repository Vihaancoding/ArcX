import SwiftUI
import AppKit

/// Wren design tokens. Every spacing, radius, type style, color layer and motion curve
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
        static let minWidth: Double = 224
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
        static let floating = dynamic(light: NSColor(white: 0.995, alpha: 1), dark: NSColor(white: 0.17, alpha: 1))
        /// Edge of a floating surface (command bar, Peek, cards): a touch firmer than a hairline,
        /// since it separates the surface from arbitrary page content behind it.
        static let floatingEdge = dynamic(light: NSColor(white: 0, alpha: 0.14), dark: NSColor(white: 1, alpha: 0.14))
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

        /// Private tabs: one calm indigo, used for the Private group's glyph and badge text…
        static let privateTint = dynamic(light: NSColor(srgbRed: 0.33, green: 0.31, blue: 0.78, alpha: 1),
                                         dark: NSColor(srgbRed: 0.66, green: 0.65, blue: 1.0, alpha: 1))
        /// …and a soft wash of it behind the group and the address pill's "Private" badge.
        static let privateWash = dynamic(light: NSColor(srgbRed: 0.33, green: 0.31, blue: 0.78, alpha: 0.10),
                                         dark: NSColor(srgbRed: 0.55, green: 0.54, blue: 0.98, alpha: 0.18))

        private static func dynamic(light: NSColor, dark: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            })
        }
    }

    /// Space theme: the space color washes the sidebar as one soft vertical gradient.
    enum Tint {
        static let topLight: Double = 0.26
        static let bottomLight: Double = 0.10
        static let topDark: Double = 0.38
        static let bottomDark: Double = 0.16
        /// Keeps palette colors recognisably the space's own while taking the edge off the
        /// brightest ones. Applied to the color itself: a `.saturation` filter on a
        /// translucent layer forces an offscreen pass and repaints in stages on a space change.
        static let saturation: CGFloat = 0.9
        /// Darkening wash toward the bottom in dark mode (depth instead of flat color).
        static let shadeDark: Double = 0.20

        /// The space color, muted for use as a background wash.
        static func wash(_ color: Color) -> Color {
            guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return color }
            var hue: CGFloat = 0, sat: CGFloat = 0, bri: CGFloat = 0, alpha: CGFloat = 0
            rgb.getHue(&hue, saturation: &sat, brightness: &bri, alpha: &alpha)
            return Color(hue: Double(hue), saturation: Double(sat * saturation), brightness: Double(bri))
        }

        /// Stops easing from `top` to `bottom` opacity along a smoothstep curve. A straight
        /// two-stop ramp has a visible crease where it starts and ends (Mach bands); eased
        /// stops flatten both ends, so the wash reads as one continuous surface.
        static func stops(_ color: Color, top: Double, bottom: Double, steps: Int = 8) -> [Gradient.Stop] {
            (0...steps).map { index in
                let t = Double(index) / Double(steps)
                let eased = t * t * (3 - 2 * t)
                return Gradient.Stop(color: color.opacity(top + (bottom - top) * eased), location: t)
            }
        }
    }

    /// Motion, by kind of change. Each is a single curve with no overshoot, so nothing bounces
    /// and nothing settles late. With "Reduce motion" on they all become instant.
    enum Motion {
        static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

        private static func curve(_ animation: Animation) -> Animation? {
            reducesMotion ? nil : animation
        }

        /// Pointer hover feedback.
        static var hover: Animation? { curve(.easeOut(duration: 0.12)) }
        /// Selection and small state changes: tab selected, favorite activated.
        static var quick: Animation? { curve(.easeOut(duration: 0.16)) }
        /// Layout changes: rows added or removed, Tidy, Clear, section appearing.
        static var standard: Animation? { curve(.easeInOut(duration: 0.22)) }
        /// Switching space: pages slide, tint cross-fades. Same duration as the swipe settle.
        static var space: Animation? { curve(.easeInOut(duration: 0.30)) }
        /// Floating surfaces (command bar, Peek) appearing and leaving.
        static var surface: Animation? { curve(.easeOut(duration: 0.18)) }
        /// Background tint following a space color edit.
        static var tint: Animation? { curve(.easeInOut(duration: 0.30)) }
    }

    /// Strokes. Borders group, separate, focus or select; they are never decoration.
    enum Border {
        /// Edge of a surface against the window: content panel, floating surfaces.
        static let hairline: CGFloat = 0.5
        /// A selection or focus ring.
        static let ring: CGFloat = 1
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

/// Quiet button for the sidebar's secondary actions (Tidy, Clear): no fill until hovered. It
/// shows a symbol and a label, or just the symbol when `iconOnly` (the label then stays as the
/// tooltip and the accessibility label, so the action keeps its name).
struct SidebarTextButton: View {
    let title: String
    var symbol: String? = nil
    var iconOnly = false
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: DS.Icon.inline, weight: .medium))
                }
                if !iconOnly || symbol == nil {
                    Text(title)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .font(DS.Font.sidebarAction)
            .foregroundStyle(hovering ? DS.Palette.textPrimary : DS.Palette.textSecondary)
            .padding(.horizontal, iconOnly ? 0 : DS.Spacing.xs)
            .frame(minWidth: iconOnly ? 26 : nil)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                    .fill(hovering ? DS.Palette.sidebarHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(title)
        .accessibilityHint(help)
        .accessibilityIdentifier("sidebar-button-\(title.lowercased())")
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
    }
}

/// The one look for surfaces that float over the page: an opaque fill, a single hairline edge and
/// a single shadow. No material, no second stroke, nothing translucent to stack.
struct FloatingSurface: ViewModifier {
    var radius: CGFloat = DS.Radius.floating
    var fill: Color = DS.Palette.floating
    var shadowRadius: CGFloat = 24

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(DS.Palette.floatingEdge, lineWidth: DS.Border.hairline))
            .shadow(color: DS.Palette.shadow, radius: shadowRadius, y: shadowRadius / 3)
    }
}

extension View {
    func floatingSurface(radius: CGFloat = DS.Radius.floating, fill: Color = DS.Palette.floating,
                         shadowRadius: CGFloat = 24) -> some View {
        modifier(FloatingSurface(radius: radius, fill: fill, shadowRadius: shadowRadius))
    }
}

extension View {
    /// Fades the leading and trailing edges of a horizontally scrolling strip, so content that
    /// continues past the edge dissolves instead of being cut through the middle of an icon.
    func horizontalEdgeFade(_ width: CGFloat = 10) -> some View {
        mask {
            HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: width)
            }
        }
    }
}
