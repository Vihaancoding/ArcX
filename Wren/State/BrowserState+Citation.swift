import AppKit
import WebKit

// Copy Citation (⌥⌘C) and Copy Citation As. Reads the page's metadata once, then copies.
extension BrowserState {
    /// The style Copy Citation uses: the last one chosen, MLA 9 at first.
    var citationStyle: CitationStyle { CitationStyle.saved(in: BrowserState.preferences) }

    /// Copies a citation for the current page. `style` nil means the last style used.
    func copyCitation(style: CitationStyle? = nil) {
        let style = style ?? citationStyle
        guard let tab = selectedTab, let url = tab.url, let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            showNotice("There's no web page to cite")
            return
        }
        style.save(to: BrowserState.preferences)
        let fallbackTitle = tab.displayTitle
        guard let webView = tab.webView else {
            // A sleeping tab: cite what the tab knows rather than waking it.
            finishCitation(CitationMetadata(raw: CitationMetadata.Raw(), pageURL: url, fallbackTitle: fallbackTitle,
                                            accessed: Date()), style: style)
            return
        }
        // One read of the page's metadata, only now, in Wren's own script world.
        webView.evaluateJavaScript(CitationMetadata.extractionScript, in: nil, in: .defaultClient) { [weak self] result in
            let values = (try? result.get()) as? [String: Any] ?? [:]
            let raw = CitationMetadata.Raw(script: values)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.finishCitation(CitationMetadata(raw: raw, pageURL: url, fallbackTitle: fallbackTitle, accessed: Date()),
                                    style: style)
            }
        }
    }

    private func finishCitation(_ metadata: CitationMetadata, style: CitationStyle) {
        CitationFormatter.format(metadata, style: style).copy()
        showNotice(CitationNotice.text(style: style, metadata: metadata))
    }
}

/// "Copied MLA 9 citation. No author or date found, so check it."
enum CitationNotice {
    static func text(style: CitationStyle, metadata: CitationMetadata) -> String {
        let copied = "Copied \(style.label) citation."
        switch (metadata.missingAuthor, metadata.missingDate) {
        case (true, true): return copied + " No author or date found, so check it."
        case (true, false): return copied + " No author found, so check it."
        case (false, true): return copied + " No date found, so check it."
        case (false, false): return copied
        }
    }
}
