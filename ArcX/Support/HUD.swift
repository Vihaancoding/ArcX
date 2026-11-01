import SwiftUI

/// The Morning Briefing's visual language: matte graphite surfaces, thin technical lines, one
/// luminous cyan, restrained violet and amber. It is used on the briefing and the developer panel
/// only; browsing, the sidebar and websites keep ArcX's normal look. The surfaces are dark in
/// both appearances, so contrast does not depend on the system setting.
enum HUD {
    static let background = Color(red: 0.040, green: 0.050, blue: 0.066)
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

/// Faint engineering grid behind the briefing. Drawn once; it never animates.
struct HUDGrid: View {
    var body: some View {
        Canvas { context, size in
            var path = Path()
            let step: CGFloat = 32
            var x: CGFloat = 0
            while x <= size.width { path.move(to: CGPoint(x: x, y: 0)); path.addLine(to: CGPoint(x: x, y: size.height)); x += step }
            var y: CGFloat = 0
            while y <= size.height { path.move(to: CGPoint(x: 0, y: y)); path.addLine(to: CGPoint(x: size.width, y: y)); y += step }
            context.stroke(path, with: .color(.white.opacity(0.028)), lineWidth: 0.5)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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

/// Corner ticks: the one decorative detail, kept small.
private struct CornerTicks: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let length: CGFloat = 7
        for (x, dx) in [(rect.minX, length), (rect.maxX, -length)] {
            for (y, dy) in [(rect.minY, length), (rect.maxY, -length)] {
                path.move(to: CGPoint(x: x + dx, y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + dy))
            }
        }
        return path
    }
}

/// A briefing module: a code, a title, an optional status and trailing control, over a thin frame.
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
                Text(title.uppercased())
                    .font(HUD.micro(10.5))
                    .tracking(1.2)
                    .foregroundStyle(HUD.textDim)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                accessory
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
            Rectangle().fill(HUD.line).frame(height: 0.5)
            content
                .padding(16)
        }
        .background(LinearGradient(colors: [HUD.panelRaised.opacity(0.9), HUD.panel], startPoint: .top, endPoint: .center))
        .overlay(Rectangle().strokeBorder(HUD.line, lineWidth: 0.5))
        .overlay(alignment: .top) { Rectangle().fill(accent.opacity(0.55)).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension HUDPanel where Accessory == EmptyView {
    init(code: String, title: String, accent: Color = HUD.cyan, @ViewBuilder content: () -> Content) {
        self.init(code: code, title: title, accent: accent, accessory: { EmptyView() }, content: content)
    }
}

/// Small bordered action in the HUD style.
struct HUDButtonStyle: ButtonStyle {
    var tint: Color = HUD.cyan
    var prominent = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(HUD.micro(10.5))
            .tracking(0.6)
            .foregroundStyle(prominent ? HUD.background : tint)
            .padding(.horizontal, 10)
            .frame(height: 26)
            .background(prominent ? tint.opacity(configuration.isPressed ? 0.75 : 1) : tint.opacity(configuration.isPressed ? 0.22 : 0.10))
            .overlay(Rectangle().strokeBorder(tint.opacity(prominent ? 0 : 0.45), lineWidth: 0.5))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Rectangle())
    }
}

/// A thin segmented-free progress bar for real quantities (time used, priorities done, focus elapsed).
struct HUDGauge: View {
    var value: Double
    var color: Color = HUD.cyan

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.white.opacity(0.08))
                Rectangle().fill(color).frame(width: max(0, min(1, value)) * proxy.size.width)
            }
        }
        .frame(height: 3)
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
            .overlay(Rectangle().strokeBorder(color.opacity(0.5), lineWidth: 0.5))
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
