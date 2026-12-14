import AppKit
import WebKit

/// Citations and page summaries for the selected tab.
extension BrowserState {
    /// The selected tab when it shows a web page (http or https), else nil.
    private var webPageTab: BrowserTab? {
        guard let tab = selectedTab, let scheme = tab.url?.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return tab
    }

    /// Runs a script that returns a string in WebKit's isolated client world (the page can't see or
    /// change it). Nil if the page isn't loaded or the script fails.
    func evaluateString(_ script: String, in webView: WKWebView?) async -> String? {
        guard let webView else { return nil }
        return await withCheckedContinuation { continuation in
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { result in
                continuation.resume(returning: try? result.get() as? String)
            }
        }
    }

    // MARK: Citations

    /// Copies a citation for the current page, as rich text (italics kept) and plain text.
    func copyCitation(_ style: CitationStyle? = nil) {
        guard let tab = webPageTab, let url = tab.url else {
            showNotice("Open a web page to cite it")
            return
        }
        let style = style ?? CitationStyle.last
        CitationStyle.last = style
        let fallbackTitle = tab.displayTitle
        Task { [weak self, weak tab] in
            guard let self else { return }
            let json = await self.evaluateString(PageMetadata.script, in: tab?.webView)
            let page = PageMetadata.from(json: json, url: url, fallbackTitle: fallbackTitle)
            let citation = Citation.make(page, style: style, accessed: Date(), calendar: .current)
            let board = NSPasteboard.general
            board.clearContents()
            if let rtf = citation.rtfData() { board.setData(rtf, forType: .rtf) }
            board.setString(citation.plain, forType: .string)
            self.showNotice(page.authors.isEmpty && page.published == nil
                            ? "Copied \(style.rawValue) citation · no author or date on this page"
                            : "Copied \(style.rawValue) citation")
        }
    }

    // MARK: Summaries

    func summarizeCurrentPage() {
        guard let tab = webPageTab, let url = tab.url else {
            showNotice("Open a web page to summarise it")
            return
        }
        guard let assistant = gate.assistant(key: GateKey.load()) else {
            showNotice("Turn on Llama (or a cloud model) in Settings › Focus to summarise pages")
            return
        }
        let source = assistant.backend.isCloud ? "Cloud model" : "Llama on this Mac"
        let cacheKey = "\(source)|\(url.absoluteString)"
        var panel = SummaryPanel(url: url, title: tab.displayTitle, source: source, phase: .loading)
        if let cached = summaryCache[cacheKey] {
            panel.phase = .ready(cached)
            summary = panel
            return
        }
        summary = panel
        let id = panel.id
        let site = url.siteHost ?? ""
        let title = tab.displayTitle
        Task { [weak self, weak tab] in
            guard let self else { return }
            let finish = { (phase: SummaryPanel.Phase) in
                if self.summary?.id == id { self.summary?.phase = phase }
            }
            if self.gate.useOllama {
                await self.ollama.refresh(model: self.gate.ollamaModel)
                switch self.ollama.status {
                case .ready: break
                case .missingModel, .pulling:
                    if self.ollama.status == .missingModel { self.ollama.startPull(model: self.gate.ollamaModel) }
                    return finish(.failed("Llama is still downloading. Try again when it's finished (Settings › Focus)."))
                default:
                    return finish(.failed("Llama isn't running. Open the Ollama app, then try again."))
                }
            }
            let text = await self.evaluateString(PageSummary.textScript, in: tab?.webView) ?? ""
            guard text.trimmingCharacters(in: .whitespacesAndNewlines).count >= PageSummary.minimumCharacters else {
                return finish(.failed("There isn't enough text on this page to summarise."))
            }
            guard self.summary?.id == id else { return }        // closed meanwhile: don't spend a model call
            do {
                let reply = try await assistant.complete(system: PageSummary.system,
                                                         user: PageSummary.prompt(title: title, site: site, text: text),
                                                         maxTokens: PageSummary.maxTokens)
                guard let points = PageSummary.parse(reply) else {
                    return finish(.failed("The model's answer couldn't be read. Try again."))
                }
                self.summaryCache[cacheKey] = points
                finish(.ready(points))
            } catch {
                finish(.failed("Couldn't reach the model: \(error.localizedDescription)"))
            }
        }
    }

    /// Saves the summary as a note on its page.
    func saveSummaryAsNote() {
        guard let panel = summary, case .ready(let points) = panel.phase else { return }
        let text = "Summary\n" + points.map { "• \($0)" }.joined(separator: "\n")
        workspace.saveNote(id: nil, url: panel.url, pageTitle: panel.title, text: text, profileID: currentProfileID)
        summary = nil
        showNotice("Summary saved to this page's notes")
    }
}
