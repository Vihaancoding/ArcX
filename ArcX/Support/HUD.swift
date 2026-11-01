import SwiftUI

/// The Morning Briefing's visual language: matte graphite surfaces, thin technical lines, one
/// luminous cyan, restrained violet and amber. It is used on the briefing and the developer panel
/// only; browsing, the sidebar and websites keep ArcX's normal look. The surfaces are dark in
/// both appearances, so contrast does not depend on the system setting.
enum HUD {
    static let background = Color(red: 0.030, green: 0.040, blue: 0.085)
    /// The briefing's backdrop: deep indigo through violet to teal-black. Glass panels sit on it.
    static let backdrop = LinearGradient(
        colors: [Color(red: 0.045, green: 0.065, blue: 0.170), Color(red: 0.100, green: 0.050, blue: 0.210), Color(red: 0.020, green: 0.100, blue: 0.160)],
        startPoint: .topLeading, endPoint: .bottomTrailing)
    static let accentGradient = LinearGradient(colors: [cyan, violet], startPoint: .leading, endPoint: .trailing)
    static let panel = Color(red: 0.070, green: 0.082, blue: 0.104)
    static let panelRaised = Color(red: 0.098, green: 0.112, blue: 0.140)
    static let line = Color.white.opacity(0.10)
    static let lineStrong = Color.white.opacity(0.20)
    static let cyan = Color(red: 0.24, green: 0.86, blue: 0.98)
    static let violet = Color(red: 0.62, green: 0.54, blue: 1.0)
    static let amber = Color(red: 1.0, green: 0.74, blue: 0.28)
    static let green = Color(red: 0.36, green: 0.88, blue: 0.62)
    static let text = Color.white.opacity(0.93)
    /// ≈ 8:1 on `panel`.
    static let textDim = Color.white.opacity(0.66)
    /// ≈ 5:1 on `panel`.
    static let textFaint = Color.white.opacity(0.50)

    /// Monospaced micro-labels for metadata.
    static func micro(_ size: CGFloat = 10) -> Font { .system(size: size, weight: .medium, design: .monospaced) }
    static let headline = Font.system(size: 15, weight: .semibold)
    static let body = Font.system(size: 13)
    static let display = Font.system(size: 30, weight: .semibold)
}

/// Colored light pooled behind the glass. Static, drawn once.
struct HUDBackdrop: View {
    var body: some View {
        ZStack {
            HUD.backdrop
            RadialGradient(colors: [HUD.cyan.opacity(0.34), .clear], center: .topLeading, startRadius: 0, endRadius: 620)
            RadialGradient(colors: [HUD.violet.opacity(0.36), .clear], center: UnitPoint(x: 0.85, y: 0.35), startRadius: 0, endRadius: 560)
            RadialGradient(colors: [Color(red: 1.0, green: 0.35, blue: 0.62).opacity(0.18), .clear], center: .bottomLeading, startRadius: 0, endRadius: 520)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Frosted glass: a material, a faint tint, a light-catching edge and a soft shadow.
struct Glass: ViewModifier {
    var radius: CGFloat = 16
    var tint: Color = .white
    var strength: Double = 1

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(LinearGradient(colors: [tint.opacity(0.14 * strength), tint.opacity(0.03 * strength)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                }
            }
            .overlay {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.07), .white.opacity(0.16)],
                                                  startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.30), radius: 20, y: 10)
    }
}

extension View {
    func glass(radius: CGFloat = 16, tint: Color = .white, strength: Double = 1) -> some View {
        modifier(Glass(radius: radius, tint: tint, strength: strength))
    }

    /// A recessed rounded field for text input inside glass.
    func glassField() -> some View {
        background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.22)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.16), lineWidth: 0.75))
    }
}

/// A status light. It pulses only while `pulsing` (real activity) and Reduce Motion is off.
struct StatusDot: View {
    var color: Color
    var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bright = false

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 6, height: 6)
            .opacity(pulsing && !reduceMotion ? (bright ? 1 : 0.35) : 1)
            .onAppear {
                guard pulsing, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { bright = true }
            }
            .accessibilityHidden(true)
    }
}

/// A briefing module: a code, a title, an optional status and trailing control, on a glass card.
struct HUDPanel<Content: View, Accessory: View>: View {
    let code: String
    let title: String
    var accent: Color = HUD.cyan
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(code)
                    .font(HUD.micro(9.5))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill(accent.opacity(0.16)))
                Text(title.uppercased())
                    .font(HUD.micro(10.5))
                    .tracking(1.4)
                    .foregroundStyle(HUD.text.opacity(0.85))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, 16)
            .frame(height: 40)
            Rectangle().fill(LinearGradient(colors: [.white.opacity(0.0), .white.opacity(0.16), .white.opacity(0.0)],
                                            startPoint: .leading, endPoint: .trailing)).frame(height: 0.75)
            content
                .padding(16)
        }
        .glass(radius: 18, tint: accent, strength: 0.7)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension HUDPanel where Accessory == EmptyView {
    init(code: String, title: String, accent: Color = HUD.cyan, @ViewBuilder content: () -> Content) {
        self.init(code: code, title: title, accent: accent, accessory: { EmptyView() }, content: content)
    }
}

/// Small glass pill action.
struct HUDButtonStyle: ButtonStyle {
    var tint: Color = HUD.cyan
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(HUD.micro(10.5))
            .tracking(0.6)
            .foregroundStyle(prominent ? Color(red: 0.02, green: 0.05, blue: 0.12) : HUD.text)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background {
                if prominent {
                    Capsule().fill(LinearGradient(colors: [tint, tint.opacity(0.72)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: tint.opacity(0.45), radius: 10, y: 2)
                } else {
                    Capsule().fill(tint.opacity(configuration.isPressed ? 0.30 : 0.16))
                }
            }
            .overlay(Capsule().strokeBorder(prominent ? Color.white.opacity(0.35) : tint.opacity(0.5), lineWidth: 0.75))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// A rounded gauge for real quantities (time used, priorities done, focus elapsed).
struct HUDGauge: View {
    var value: Double
    var color: Color = HUD.cyan

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule().fill(LinearGradient(colors: [color, color.opacity(0.55)], startPoint: .trailing, endPoint: .leading))
                    .frame(width: max(4, max(0, min(1, value)) * proxy.size.width))
                    .shadow(color: color.opacity(0.5), radius: 4)
            }
        }
        .frame(height: 5)
        .accessibilityElement()
        .accessibilityValue("\(Int((min(1, max(0, value)) * 100).rounded())) percent")
    }
}

/// Dimmed monospaced metadata ("OPEN", "ARCHIVED", "2H AGO").
struct HUDTag: View {
    let text: String
    var color: Color = HUD.textFaint

    var body: some View {
        Text(text.uppercased())
            .font(HUD.micro(9))
            .tracking(0.8)
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
            .overlay(Capsule().strokeBorder(color.opacity(0.45), lineWidth: 0.5))
    }
}

/// Empty, loading and error states share one quiet look.
struct HUDNote: View {
    var symbol: String = "circle.dotted"
    let text: String
    var color: Color = HUD.textFaint

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 11)).foregroundStyle(color)
            Text(text).font(.system(size: 12)).foregroundStyle(HUD.textDim).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

enum HUDFormat {
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    static func relative(_ date: Date, now: Date = Date()) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: now)
    }

    static func greeting(hour: Int) -> String {
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        case 17..<22: return "Good evening"
        default: return "Working late"
        }
    }
}
