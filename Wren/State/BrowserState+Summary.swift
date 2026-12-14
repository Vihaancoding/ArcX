import AppKit
import WebKit
import SwiftUI

// Summarise This Page: reads the page once, then hands it to `PageSummarizer`.
extension BrowserState {
    /// ⌥⌘S: opens the panel and summarises the current page; closes it if it is already open.
    func toggleSummaryPanel() {
        if summaryPanelVisible {
            closeSummaryPanel()
        } else {
            summarizeCurrentPage()
        }
    }

    /// Closing the panel stops a summary that is still running.
    func closeSummaryPanel() {
        summarizer.cancel()
        withAnimation(DS.Motion.standard) { summaryPanelVisible = false }
    }

    /// The panel is about one page. Another tab is selected: stop and clear it, so Copy, Save as
    /// Note and Regenerate can never act on a page that is no longer showing.
    func summaryTabChanged() {
        guard summaryPanelVisible || summarizer.phase != .idle else { return }
        summarizer.reset()
    }

    /// Regenerate and Try Again: the page the panel is about, not whatever tab is selected now.
    /// Without page text (the page could not be read) it reads the current page again.
    func regenerateSummary() {
        guard let page = summarizer.page, !page.text.isEmpty else {
            summarizeCurrentPage(regenerate: true)
            return
        }
        let cacheable = !summarizer.pageIsPrivate
        summarizer.showLoading()
        summarizer.start(page, cacheable: cacheable, regenerate: true)
    }

    /// Opens the panel and summarises the current tab. `regenerate` asks the model again.
    func summarizeCurrentPage(regenerate: Bool = false) {
        withAnimation(DS.Motion.standard) { summaryPanelVisible = true }
        guard let tab = selectedTab, let url = tab.url, let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" || scheme == "file" else {
            summarizer.fail(.noPageText)
            return
        }
        guard let webView = tab.webView else {
            summarizer.fail(.noPageText, page: PageText(title: tab.displayTitle, url: url, text: ""))
            return
        }
        let token = summarizer.showLoading()
        let cacheable = !tab.isPrivate
        let fallbackTitle = tab.displayTitle
        // One read of the page, only now, in Wren's own script world. Nothing watches or polls it.
        webView.evaluateJavaScript(PageText.extractionScript, in: nil, in: .defaultClient) { [weak self] result in
            let values = (try? result.get()) as? [String: Any] ?? [:]
            let pageTitle = values["title"] as? String ?? ""
            let pageText = values["text"] as? String ?? ""
            Task { @MainActor [weak self] in
                guard let self else { return }
                let page = PageText(title: pageTitle.isEmpty ? fallbackTitle : pageTitle, url: url, text: pageText)
                // Ignored if the request was cancelled (Cancel, panel closed, tab changed) meanwhile.
                self.summarizer.start(page, cacheable: cacheable, regenerate: regenerate, token: token)
            }
        }
    }

    /// The three points as plain text, one per line.
    var summaryPlainText: String? {
        guard case .done(let entry) = summarizer.phase else { return nil }
        return entry.points.map { "• " + $0 }.joined(separator: "\n")
    }

    func copySummary() {
        guard let text = summaryPlainText else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        showNotice("Copied summary")
    }

    /// Saves the points as a note on the page, in the same notes as Add Note to This Page.
    func saveSummaryAsNote() {
        guard !summarizer.pageIsPrivate else {
            showNotice(Self.privateSaveNotice)
            return
        }
        guard let text = summaryPlainText, let page = summarizer.page, PageIdentity.key(page.url) != nil else {
            showNotice("Notes attach to web pages")
            return
        }
        if workspace.saveNote(id: nil, url: page.url, pageTitle: page.title, text: "Summary\n" + text,
                              profileID: currentProfileID) != nil {
            showNotice("Saved summary as a note")
        } else {
            showNotice("Couldn't save the note")
        }
    }
}
