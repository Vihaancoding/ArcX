import SwiftUI
import AppKit

struct BrowserCommands: Commands {
    @ObservedObject var state: BrowserState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { state.toggleCommandBar() }
                .keyboardShortcut("t")
            Button("Open Location…") { state.showCommandBar(newTab: false) }
                .keyboardShortcut("l")
            Button("Command Bar…") { state.showCommandBar(newTab: false) }
                .keyboardShortcut("k")
            Button("Reopen Closed Tab") { state.reopenClosedTab() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
                .disabled(state.closedTabs.isEmpty)
            Divider()
            Button("Import from Arc…") { openWindow(id: "arc-import") }
        }

        // Replaces File > Close (Cmd+W) and Save (Cmd+S).
        CommandGroup(replacing: .saveItem) {
            Button("Close Tab") {
                withAnimation(DS.Motion.standard) { state.closeSelectedTab() }
            }
                .keyboardShortcut("w")
            Button("Close Window") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            Divider()
            Button("Save Page As…") { state.savePageAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            Button("Export as PDF…") { state.exportPDF() }
        }

        CommandGroup(replacing: .printItem) {
            Button("Page Setup…") { state.showPageSetup() }
            Button("Print…") { state.printPage() }
                .keyboardShortcut("p")
        }

        CommandGroup(replacing: .textEditing) {
            Button("Find…") { state.showFindBar() }
                .keyboardShortcut("f")
            Button("Find Next") { state.find(backwards: false) }
                .keyboardShortcut("g")
            Button("Find Previous") { state.find(backwards: true) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .sidebar) {
            Button(state.sidebarVisible ? "Hide Sidebar" : "Show Sidebar") { state.toggleSidebar() }
                .keyboardShortcut("s")
            Divider()
            Button("Reload Page") { state.reload() }
                .keyboardShortcut("r")
            Button("Reload Page From Origin") { state.reloadFromOrigin() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
            Button("Stop Loading") { state.stopLoading() }
                .keyboardShortcut(".")
            Divider()
            Button("Zoom In") { state.zoomIn() }
                .keyboardShortcut("=")
            Button("Zoom Out") { state.zoomOut() }
                .keyboardShortcut("-")
            Button("Actual Size") { state.resetZoom() }
                .keyboardShortcut("0")
            Divider()
            Button(state.splitTabID == nil ? "Open Split View" : "Close Split View") { state.toggleSplit() }
                .keyboardShortcut("=", modifiers: [.control, .shift])
            Button("Picture in Picture") { state.togglePictureInPicture() }
                .keyboardShortcut("p", modifiers: [.command, .option])
            Divider()
            // Only enabled while a Peek is open, so pages keep Esc and ⌘O otherwise.
            Button("Open Peek as Tab") { state.expandPeek() }
                .keyboardShortcut("o")
                .disabled(state.peekTab == nil)
            Button("Close Peek") { state.closePeek() }
                .keyboardShortcut(.escape, modifiers: [])
                // The command bar handles its own Esc.
                .disabled(state.peekTab == nil || state.commandBarVisible)
        }

        CommandMenu("History") {
            Button("Back") { state.goBack() }
                .keyboardShortcut("[")
            Button("Forward") { state.goForward() }
                .keyboardShortcut("]")
            Divider()
            Button("Show All History") {
                state.historySection = .history
                openWindow(id: "history")
            }
            .keyboardShortcut("y")
            Button("Show Archived Tabs") {
                state.historySection = .archived
                openWindow(id: "history")
            }
        }

        CommandMenu("Tabs") {
            Button("Next Tab") { state.selectAdjacentTab(offset: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Previous Tab") { state.selectAdjacentTab(offset: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
            Button("Next Tab (Alternate)") { state.selectAdjacentTab(offset: 1) }
                .keyboardShortcut(.tab, modifiers: [.control])
            Button("Previous Tab (Alternate)") { state.selectAdjacentTab(offset: -1) }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
            Divider()
            Button("Pin / Unpin Tab") {
                if let tab = state.selectedTab {
                    withAnimation(DS.Motion.standard) { state.togglePin(tab) }
                }
            }
            .keyboardShortcut("d")
            Button("Back to Pinned URL") {
                if let tab = state.selectedTab { state.resetPinnedTab(tab) }
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            Button("Set Pinned URL to This Page") {
                if let tab = state.selectedTab { state.setPinnedURLToCurrentPage(tab) }
            }
            Button("Copy Link") { state.copyCurrentLink() }
                .keyboardShortcut("c", modifiers: [.command, .shift])
            Button("Rename Tab…") {
                if let tab = state.selectedTab { state.beginRename(tab) }
            }
            Button("Add to Favorites") {
                if let tab = state.selectedTab { state.addToFavorites(tab) }
            }
            Divider()
            ForEach(1..<10, id: \.self) { number in
                Button("Select Tab \(number)") { state.selectTab(atIndex: number - 1) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))), modifiers: .command)
            }
        }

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

        CommandMenu("Spaces") {
            Button("Switch Space…") { state.showCommandBar(newTab: false, scope: .spaces) }
                .keyboardShortcut("p", modifiers: [.command, .shift])
            Button("Next Space") { state.selectAdjacentSpace(offset: 1) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Previous Space") { state.selectAdjacentSpace(offset: -1) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("New Space…") { state.spaceSheet = .create }
            Divider()
            ForEach(Array(state.spaces.prefix(9).enumerated()), id: \.element.id) { index, space in
                Button(space.name) { state.selectSpace(space) }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .control)
            }
        }

        CommandGroup(after: .windowArrangement) {
            Divider()
            Button("Tab Memory (Debug)") { openWindow(id: "memory") }
                .keyboardShortcut("m", modifiers: [.command, .option])
            Button("Import from Arc…") { openWindow(id: "arc-import") }
            Button("Add Extension…") { state.extensions.chooseAndInstall() }
        }
    }
}
