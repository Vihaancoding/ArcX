import SwiftUI

/// Settings › Briefing: whether the Morning Briefing exists, when it opens, and what it reads.
struct BriefingSettingsView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        BriefingPane(settings: state.briefing, workspace: state.workspace, agenda: state.agenda)
    }
}

private struct BriefingPane: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var settings: BriefingSettings
    @ObservedObject var workspace: WorkspaceStore
    @ObservedObject var agenda: DayAgenda

    var body: some View {
        Form {
            Section {
                Toggle("Enable the Morning Briefing", isOn: $settings.enabled)
                Toggle("Show it the first time ArcX opens each day", isOn: $settings.autoShow)
                    .disabled(!settings.enabled)
                Button("Open Now") { state.showBriefing() }.disabled(!settings.enabled)
            } footer: {
                Text("Turning it off removes it from the start page, the command bar and the menus. Everything it shows is read on this Mac.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Show the intelligence feed", isOn: $settings.showFeed).disabled(!settings.enabled)
                if workspace.data.feeds.isEmpty {
                    Text("No feeds. Add RSS or Atom feeds from the feed module in the briefing.").foregroundStyle(.secondary)
                }
                ForEach(workspace.data.feeds) { feed in
                    LabeledContent(feed.displayName) {
                        Button("Remove") { workspace.removeFeed(feed) }
                    }
                }
            } header: { Text("Feeds") } footer: {
                Text("ArcX contacts a feed only when you add it, when the briefing opens and its data is over 30 minutes old, or when you press refresh. Requests carry no cookies.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                Toggle("Show today's calendar events", isOn: Binding(
                    get: { settings.calendarOn }, set: { state.setAgendaSource(.calendar, on: $0) }))
                Toggle("Show reminders due today", isOn: Binding(
                    get: { settings.remindersOn }, set: { state.setAgendaSource(.reminders, on: $0) }))
            } header: { Text("Your day") } footer: {
                Text("macOS asks for access the first time you turn a source on. Each source is separate and can be turned off here at any time.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                LabeledContent("Reading Queue", value: "\(workspace.data.reading.count) pages")
                LabeledContent("Notes", value: "\(workspace.data.notes.count)")
                LabeledContent("Captured items", value: "\(workspace.data.captures.count)")
                LabeledContent("Saved sessions", value: "\(workspace.data.sessions.count)")
            } header: { Text("Stored on this Mac") } footer: {
                Text("Notes, the queue, captures and sessions are kept in ArcX's local data folder. They are never uploaded.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Settings › Developer: the switch for the developer menus and the Web Inspector.
struct DeveloperSettingsView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        DeveloperPane(settings: state.briefing)
    }
}

private struct DeveloperPane: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var settings: BriefingSettings

    var body: some View {
        Form {
            Section {
                Toggle("Developer Mode", isOn: Binding(
                    get: { settings.developerMode },
                    set: { settings.developerMode = $0; state.applyDeveloperMode() }))
            } footer: {
                Text("Adds the Developer menu and the page's Developer context menu, and lets Safari and the Web Inspector attach to pages. Off removes them and makes pages not inspectable.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Shortcuts") {
                LabeledContent("Web Inspector", value: "⌥⌘I")
                LabeledContent("View Page Source", value: "⌥⌘U")
                LabeledContent("JavaScript Console", value: "⌥⌘J")
                LabeledContent("Navigation Diagnostics", value: "⌥⌘L")
                LabeledContent("Viewport Tools", value: "⌥⌘V")
                LabeledContent("Search Open Tabs", value: "⇧⌘A")
            }
            Section {
                Text("Navigation Diagnostics lists what WebKit reports about navigations (start, redirects, commit, finish, failures, process crashes). It is not a network inspector. Viewport Tools resize the page area; they do not emulate a device.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
