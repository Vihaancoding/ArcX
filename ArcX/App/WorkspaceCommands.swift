import SwiftUI
import AppKit

/// The Tools and Developer menus. Separate from `BrowserCommands`, which is at the limit of what
/// one command builder accepts.
struct WorkspaceCommands: Commands {
    @ObservedObject var state: BrowserState

    var body: some Commands {
        CommandMenu("Tools") {
            Button("Morning Briefing") { state.toggleBriefing() }
                .keyboardShortcut("b", modifiers: [.command, .shift])
                .disabled(!state.briefing.enabled)
            Button("Quick Capture…") { state.showCommandBar(newTab: true, text: "+ ") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Add Note to This Page…") { state.beginNote() }
                .disabled(PageIdentity.key(state.selectedTab?.url) == nil)
            Button("Save Page to Reading Queue") { state.saveCurrentPageToReadingQueue() }
                .disabled(state.selectedTab?.url == nil)
            Divider()
            Button("Summarise This Page") { state.summarizeCurrentPage() }
                .keyboardShortcut("s", modifiers: [.command, .option])
                .disabled(PageIdentity.key(state.selectedTab?.url) == nil)
            Button("Copy Citation (\(CitationStyle.last.rawValue))") { state.copyCitation() }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .disabled(PageIdentity.key(state.selectedTab?.url) == nil)
            Menu("Copy Citation As") {
                ForEach(CitationStyle.allCases) { style in
                    Button(style.label) { state.copyCitation(style) }
                }
            }
            .disabled(PageIdentity.key(state.selectedTab?.url) == nil)
            Toggle("Allow Ads on This Site", isOn: Binding(
                get: { state.selectedTab?.url?.siteHost.map { state.contentBlocker.isAllowed($0) } ?? false },
                set: { state.setAdsAllowed($0) }
            ))
            .disabled(state.selectedTab?.url?.siteHost == nil || !state.contentBlocker.isEnabled)
            Divider()
            Button("Search Open Tabs…") { state.showTabSearch() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Button("Close Duplicate Tabs…") { state.confirmCloseDuplicates() }
                .disabled(state.duplicateTabGroups().isEmpty)
            Button("Save Space as Session…") { state.sessionNameDraft = state.currentSpace?.name ?? "" }
                .disabled(state.currentSpace == nil)
        }

        CommandMenu("Developer") {
            Button("Open Web Inspector") { state.perform(.inspect) }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .disabled(state.selectedTab?.webView == nil || !state.briefing.developerMode)
            Button("View Page Source") { state.perform(.viewSource) }
                .keyboardShortcut("u", modifiers: [.command, .option])
                .disabled(state.selectedTab == nil || !state.briefing.developerMode)
            Button("JavaScript Console") { state.toggleDevPanel(.console) }
                .keyboardShortcut("j", modifiers: [.command, .option])
                .disabled(!state.briefing.developerMode)
            Button("Navigation Diagnostics") { state.toggleDevPanel(.diagnostics) }
                .keyboardShortcut("l", modifiers: [.command, .option])
                .disabled(!state.briefing.developerMode)
            Button("Viewport Tools") { state.toggleDevPanel(.viewport) }
                .keyboardShortcut("v", modifiers: [.command, .option])
                .disabled(!state.briefing.developerMode)
            Divider()
            Button("Copy Page URL") { state.perform(.copyURL) }
                .disabled(state.selectedTab?.url == nil || !state.briefing.developerMode)
            Button("Copy Page Title and URL") { state.perform(.copyTitleAndURL) }
                .disabled(state.selectedTab?.url == nil || !state.briefing.developerMode)
            Button("Clear Data for This Site…") { state.perform(.clearSiteData) }
                .disabled(state.selectedTab?.url?.host() == nil || !state.briefing.developerMode)
            Divider()
            Toggle("Developer Mode", isOn: Binding(
                get: { state.briefing.developerMode },
                set: { state.briefing.developerMode = $0; state.applyDeveloperMode() }
            ))
        }
    }
}
