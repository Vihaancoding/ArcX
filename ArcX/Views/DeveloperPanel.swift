import SwiftUI
import AppKit
import WebKit

/// Developer tools docked under the page: navigation log, a console for deliberate one-off
/// JavaScript, the page's source and viewport sizing. The real Web Inspector is a click away.
struct DeveloperPanel: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var diagnostics: NavigationDiagnostics
    let selected: DevPanelTab

    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(HUD.lineStrong).frame(height: 0.5)
            HStack(spacing: 4) {
                ForEach(DevPanelTab.allCases) { tab in
                    Button {
                        state.openDevPanel(tab)
                    } label: {
                        Label(tab.rawValue.uppercased(), systemImage: tab.symbol)
                            .font(HUD.micro(10)).tracking(0.8)
                            .foregroundStyle(tab == selected ? HUD.cyan : HUD.textDim)
                            .padding(.horizontal, 10).frame(height: 28)
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(tab == selected ? HUD.cyan : .clear).frame(height: 1)
                            }
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dev-tab-\(tab.rawValue)")
                    .accessibilityAddTraits(tab == selected ? .isSelected : [])
                }
                Spacer()
                Button("WEB INSPECTOR") { state.perform(.inspect) }
                    .buttonStyle(HUDButtonStyle())
                    .help("Open WebKit's Web Inspector for this page  ⌥⌘I")
                Button {
                    state.closeDevPanel()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                        .frame(width: 24, height: 24).contentShape(Rectangle())
                }
                .buttonStyle(.plain).foregroundStyle(HUD.textDim)
                .accessibilityLabel("Close developer panel")
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            Rectangle().fill(HUD.line).frame(height: 0.5)
            Group {
                switch selected {
                case .diagnostics: NavigationLogView(diagnostics: diagnostics)
                case .console: ConsoleView()
                case .source: SourceView()
                case .viewport: ViewportControls()
                }
            }
            .frame(height: 220)
        }
        .background(ZStack { HUD.backdrop; Rectangle().fill(.ultraThinMaterial) })
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Developer tools")
        .accessibilityIdentifier("developer-panel")
    }
}

// MARK: - Navigation log

private struct NavigationLogView: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var diagnostics: NavigationDiagnostics
    @State private var onlyThisTab = true

    var body: some View {
        let events = diagnostics.events.filter { !onlyThisTab || $0.tabID == state.selectedTab?.id }
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let tab = state.selectedTab {
                    StatusDot(color: tab.isLoading ? HUD.cyan : HUD.textFaint, pulsing: tab.isLoading)
                    Text(tab.isLoading ? "LOADING \(Int(tab.progress * 100))%" : "IDLE")
                        .font(HUD.micro(10)).foregroundStyle(tab.isLoading ? HUD.cyan : HUD.textFaint)
                }
                Text("NAVIGATION DIAGNOSTICS — WEBKIT NAVIGATION CALLBACKS ONLY, NOT A NETWORK INSPECTOR")
                    .font(HUD.micro(9)).foregroundStyle(HUD.textFaint).lineLimit(1)
                Spacer()
                Toggle("This tab only", isOn: $onlyThisTab).toggleStyle(.checkbox).font(.system(size: 11))
                Button("CLEAR") { diagnostics.clear() }.buttonStyle(HUDButtonStyle())
            }
            .padding(.horizontal, 12).frame(height: 30)
            Rectangle().fill(HUD.line).frame(height: 0.5)
            if events.isEmpty {
                HUDNote(symbol: "waveform.path.ecg", text: "No navigation events yet. Load or reload a page.")
                    .padding(14)
                Spacer(minLength: 0)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(events) { event in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(event.time.formatted(.dateTime.hour().minute().second()))
                                        .font(HUD.micro(10)).foregroundStyle(HUD.textFaint)
                                    Text(event.kind.rawValue).font(HUD.micro(10)).foregroundStyle(color(event.kind))
                                        .frame(width: 62, alignment: .leading)
                                    Text(event.detail).font(HUD.micro(10.5)).foregroundStyle(HUD.text)
                                        .textSelection(.enabled).lineLimit(2)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 3)
                                .accessibilityElement(children: .combine)
                                .accessibilityIdentifier("nav-\(event.kind.rawValue)")
                                .id(event.id)
                            }
                        }
                    }
                    .onChange(of: diagnostics.events.count) {
                        if let last = events.last { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                    .onAppear { if let last = events.last { proxy.scrollTo(last.id, anchor: .bottom) } }
                }
            }
        }
        .accessibilityIdentifier("navigation-log")
    }

    private func color(_ kind: DiagnosticEvent.Kind) -> Color {
        switch kind {
        case .failed, .terminated: return HUD.amber
        case .finished: return HUD.green
        case .redirect: return HUD.violet
        default: return HUD.cyan
        }
    }
}

// MARK: - Console

private struct ConsoleView: View {
    @EnvironmentObject private var state: BrowserState

    struct Line: Identifiable {
        let id = UUID()
        let text: String
        let isError: Bool
        let isInput: Bool
    }

    @State private var input = ""
    @State private var lines: [Line] = []
    @State private var running = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Text("RUNS ONLY WHEN YOU PRESS RUN · IN THE PAGE'S OWN CONTEXT · OUTPUT IS NOT SAVED")
                    .font(HUD.micro(9)).foregroundStyle(HUD.textFaint).lineLimit(1)
                Spacer()
                Button("OPEN INSPECTOR CONSOLE") { state.perform(.inspect) }.buttonStyle(HUDButtonStyle())
                Button("CLEAR") { lines = [] }.buttonStyle(HUDButtonStyle())
            }
            .padding(.horizontal, 12).frame(height: 30)
            Rectangle().fill(HUD.line).frame(height: 0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if lines.isEmpty {
                        HUDNote(symbol: "terminal", text: "Type an expression and press Run (⌘Return). For full console output use the Web Inspector.")
                    }
                    ForEach(lines) { line in
                        Text((line.isInput ? "› " : "") + line.text)
                            .font(HUD.micro(11))
                            .foregroundStyle(line.isError ? HUD.amber : (line.isInput ? HUD.cyan : HUD.text))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
            }
            Rectangle().fill(HUD.line).frame(height: 0.5)
            HStack(spacing: 8) {
                TextField("JavaScript", text: $input, axis: .vertical)
                    .textFieldStyle(.plain).font(HUD.micro(12)).foregroundStyle(HUD.text)
                    .lineLimit(1...3)
                    .accessibilityIdentifier("console-input")
                Button("RUN") { run() }
                    .buttonStyle(HUDButtonStyle(prominent: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || running || state.selectedTab?.webView == nil)
                    .accessibilityIdentifier("console-run")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
        }
    }

    private func run() {
        guard let webView = state.selectedTab?.webView else { return }
        let code = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        lines.append(Line(text: code, isError: false, isInput: true))
        input = ""
        running = true
        webView.evaluateJavaScript(code, in: nil, in: .page) { result in
            Task { @MainActor in
                running = false
                switch result {
                case .success(let value):
                    lines.append(Line(text: Self.describe(value), isError: false, isInput: false))
                case .failure(let error) where (error as NSError).domain == WKErrorDomain
                    && (error as NSError).code == WKError.javaScriptResultTypeIsUnsupported.rawValue:
                    lines.append(Line(text: "undefined", isError: false, isInput: false))
                case .failure(let error):
                    let info = (error as NSError).userInfo
                    let message = (info["WKJavaScriptExceptionMessage"] as? String) ?? error.localizedDescription
                    let at = (info["WKJavaScriptExceptionLineNumber"] as? Int).map { " (line \($0))" } ?? ""
                    lines.append(Line(text: message + at, isError: true, isInput: false))
                }
                if lines.count > 200 { lines.removeFirst(lines.count - 200) }
            }
        }
    }

    private static func describe(_ value: Any?) -> String {
        guard let value else { return "undefined" }
        if value is NSNull { return "null" }
        if JSONSerialization.isValidJSONObject(value),
           let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]) {
            return String(decoding: data.prefix(4000), as: UTF8.self)
        }
        return String(String(describing: value).prefix(4000))
    }
}

// MARK: - Source

private struct SourceView: View {
    @EnvironmentObject private var state: BrowserState
    @State private var text: String?
    @State private var failure: String?
    @State private var loading = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text("THE PAGE'S MAIN RESOURCE AS LOADED (FROM WEBKIT'S WEB ARCHIVE)")
                    .font(HUD.micro(9)).foregroundStyle(HUD.textFaint).lineLimit(1)
                Spacer()
                Button("COPY") { if let text { copyToPasteboard(text) ; state.showNotice("Copied page source") } }
                    .buttonStyle(HUDButtonStyle()).disabled(text == nil)
                Button("RELOAD SOURCE") { Task { await load() } }.buttonStyle(HUDButtonStyle())
            }
            .padding(.horizontal, 12).frame(height: 30)
            Rectangle().fill(HUD.line).frame(height: 0.5)
            if let text {
                SourceTextView(text: text)
            } else if let failure {
                HUDNote(symbol: "exclamationmark.triangle", text: failure, color: HUD.amber).padding(14)
                Spacer(minLength: 0)
            } else {
                HUDNote(symbol: "hourglass", text: loading ? "Reading the page source…" : "No source loaded.").padding(14)
                Spacer(minLength: 0)
            }
        }
        .task(id: state.selectedTab?.id) { await load() }
    }

    private func load() async {
        loading = true
        text = nil
        failure = nil
        switch await state.loadPageSource(for: state.selectedTab) {
        case .success(let source): text = source.count > 400_000 ? String(source.prefix(400_000)) + "\n… (truncated for display; Copy copies the shown part)" : source
        case .failure(let error): failure = error.message
        }
        loading = false
    }
}

/// A read-only, selectable, monospaced text view that stays fast for large pages.
private struct SourceTextView: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        guard let textView = scroll.documentView as? NSTextView else { return scroll }
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.textColor = NSColor(white: 0.9, alpha: 1)
        textView.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.setAccessibilityLabel("Page source")
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
        textView.scrollToBeginningOfDocument(nil)
    }
}

// MARK: - Viewport

private struct ViewportControls: View {
    @EnvironmentObject private var state: BrowserState
    @State private var width = "1280"
    @State private var height = "800"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("VIEWPORT")
                    .font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textFaint)
                Text(state.viewport.map { $0.label + "  ·  " + $0.name.uppercased() } ?? "FULL SIZE (NORMAL)")
                    .font(HUD.micro(12)).foregroundStyle(state.viewport == nil ? HUD.textDim : HUD.cyan)
                    .accessibilityIdentifier("viewport-label")
                Spacer()
                Button("RESET TO NORMAL") { state.setViewport(nil) }.buttonStyle(HUDButtonStyle())
                    .disabled(state.viewport == nil)
                    .accessibilityIdentifier("viewport-reset")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ViewportSize.presets, id: \.label) { preset in
                        Button {
                            state.setViewport(preset)
                            width = String(preset.width); height = String(preset.height)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name.uppercased()).font(HUD.micro(9.5)).foregroundStyle(HUD.textDim)
                                Text(preset.label).font(HUD.micro(12)).foregroundStyle(state.viewport == preset ? HUD.cyan : HUD.text)
                            }
                            .padding(.horizontal, 10).frame(height: 40)
                            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(state.viewport == preset ? HUD.cyan : HUD.line, lineWidth: 0.5))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(preset.name), \(preset.label)")
                        .accessibilityIdentifier("viewport-\(preset.width)")
                    }
                }
            }
            HStack(spacing: 8) {
                Text("CUSTOM").font(HUD.micro(10)).tracking(1).foregroundStyle(HUD.textFaint)
                TextField("Width", text: $width).textFieldStyle(.roundedBorder).frame(width: 70)
                Text("×").foregroundStyle(HUD.textFaint)
                TextField("Height", text: $height).textFieldStyle(.roundedBorder).frame(width: 70)
                Button("APPLY") {
                    if let w = Int(width), let h = Int(height), ViewportSize.limits.contains(w), ViewportSize.limits.contains(h) {
                        state.setViewport(ViewportSize(width: w, height: h, name: "Custom"))
                    } else {
                        state.showNotice("Sizes run from 200 to 4000")
                    }
                }
                .buttonStyle(HUDButtonStyle())
            }
            Text("THIS RESIZES THE PAGE'S LAYOUT AREA. IT IS NOT DEVICE EMULATION: THE USER AGENT, TOUCH INPUT AND PIXEL DENSITY ARE THOSE OF THIS MAC. A SIZE LARGER THAN THE WINDOW IS SHRUNK TO FIT.")
                .font(HUD.micro(9)).foregroundStyle(HUD.textFaint).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
    }
}

// MARK: - Viewport host

/// Shows a tab's page at a chosen size, centered on a dark field, with the size labelled.
struct ViewportHost: View {
    @ObservedObject var tab: BrowserTab
    let size: ViewportSize

    var body: some View {
        GeometryReader { proxy in
            let w = min(CGFloat(size.width), proxy.size.width)
            let h = min(CGFloat(size.height), proxy.size.height)
            ZStack {
                HUD.background
                WebViewRepresentable(tab: tab)
                    .frame(width: w, height: h)
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(HUD.cyan.opacity(0.6), lineWidth: 0.75))
            }
            .overlay(alignment: .topLeading) {
                Text("\(Int(w)) × \(Int(h))" + (w < CGFloat(size.width) || h < CGFloat(size.height) ? "  (fit to window; requested \(size.label))" : ""))
                    .font(HUD.micro(10)).foregroundStyle(HUD.cyan)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(HUD.background.opacity(0.85))
                    .padding(8)
                    .accessibilityIdentifier("viewport-size-badge")
            }
        }
    }
}
