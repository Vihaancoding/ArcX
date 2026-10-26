import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            PrivacySettingsView()
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
            ImportSettingsView()
                .tabItem { Label("Import", systemImage: "square.and.arrow.down") }
            PasswordsSettingsView()
                .tabItem { Label("Passwords", systemImage: "key") }
        }
        .frame(width: 560, height: 560)
    }
}

private struct GeneralSettingsView: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow
    @AppStorage(TabSleepManager.minutesKey) private var sleepMinutes = TabSleepManager.defaultMinutes
    @AppStorage(SearchEngine.defaultsKey) private var searchEngine = SearchEngine.google.rawValue
    @AppStorage(BrowserState.archiveHoursKey) private var archiveHours = BrowserState.defaultArchiveHours
    @AppStorage("quietSidebar") private var quietSidebar = true
    @AppStorage(BrowserState.peekFromPinnedKey) private var peekFromPinned = true
    @AppStorage(BrowserState.autoPictureInPictureKey) private var autoPictureInPicture = true

    private let options: [(String, Int)] = [
        ("1 minute", 1), ("5 minutes", 5), ("10 minutes", 10), ("15 minutes", 15),
        ("30 minutes", 30), ("1 hour", 60), ("2 hours", 120), ("Never", 0)
    ]

    var body: some View {
        Form {
            Section("Tab sleeping") {
                Picker("Put background tabs to sleep after", selection: $sleepMinutes) {
                    ForEach(options.indices, id: \.self) { index in
                        Text(options[index].0).tag(options[index].1)
                    }
                }
                Text("Sleeping tabs release their WebKit process and keep only URL, title, favicon, scroll position and a small snapshot. Tabs playing audio or video, in Picture in Picture, in fullscreen, using the camera/microphone, or downloading are never put to sleep.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Open Tab Memory Debug View") { openWindow(id: "memory") }
            }
            Section("Search") {
                Picker("Search engine", selection: $searchEngine) {
                    ForEach(SearchEngine.allCases) { engine in
                        Text(engine.name).tag(engine.rawValue)
                    }
                }
            }
            Section("Today tabs") {
                Picker("Archive unused Today tabs after", selection: $archiveHours) {
                    Text("12 hours").tag(12)
                    Text("24 hours").tag(24)
                    Text("7 days").tag(24 * 7)
                    Text("30 days").tag(24 * 30)
                    Text("Never").tag(0)
                }
                Text("Pinned tabs are never archived. Archived tabs can be reopened from History › Archived.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Peek") {
                Toggle("Open links from pinned tabs to other sites in Peek", isOn: $peekFromPinned)
                Text("⇧-click any link, or right-click › Open Link in Peek, to preview it over the current page. Sign-in popups also open in a Peek. Press Esc to close it or ⌘O to keep it as a tab.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Picture in Picture") {
                Toggle("Automatically float videos when switching tabs", isOn: $autoPictureInPicture)
                Text("A video playing with sound moves into Picture in Picture when you leave its tab, and back when you return. Press ⌥⌘P to toggle it yourself.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Appearance") {
                Toggle("Quiet sidebar while reading", isOn: $quietSidebar)
                Text("The sidebar softens when your pointer leaves it, so the page stays in focus. Swipe with two fingers over the sidebar to switch spaces.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: sleepMinutes) {
            state.sleepManager.reschedule()
        }
    }
}

private struct PrivacySettingsView: View {
    @EnvironmentObject private var state: BrowserState
    @AppStorage(ContentBlocker.enabledKey) private var blockerEnabled = true
    @State private var clearing = false
    @State private var cleared: String?

    var body: some View {
        Form {
            Section("Content blocking") {
                Toggle("Block common ads and trackers", isOn: $blockerEnabled)
                BlockerStatus(blocker: state.contentBlocker)
                Text("Uses WebKit’s compiled content rule lists (WKContentRuleList). Blocking happens inside WebKit — no JavaScript is injected into pages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Website data") {
                if let space = state.currentSpace {
                    LabeledContent("Current space", value: space.name)
                    Button(clearing ? "Clearing…" : "Clear Cookies & Website Data for “\(space.name)”") {
                        clearing = true
                        Task {
                            await state.clearWebsiteData(for: space)
                            clearing = false
                            cleared = "Cleared website data for \(space.name)."
                        }
                    }
                    .disabled(clearing)
                }
                if let cleared {
                    Text(cleared).font(.caption).foregroundStyle(.secondary)
                }
                Text("Every space has its own isolated, persistent cookie and storage container.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: blockerEnabled) {
            state.applyContentBlocker()
        }
    }
}

private struct BlockerStatus: View {
    @ObservedObject var blocker: ContentBlocker

    var body: some View {
        LabeledContent("Status", value: blocker.status)
    }
}

private struct ImportSettingsView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("Arc") {
                Text("Import spaces, pinned tabs, favorites, folders, open tabs, bookmarks and history from Arc. Passwords and cookies are optional and need extra confirmation.")
                    .font(.callout)
                Button("Import from Arc…") { openWindow(id: "arc-import") }
            }
            Section("What can’t be imported") {
                ForEach(ArcImporter.notImportable, id: \.self) { line in
                    Text("• " + line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct PasswordsSettingsView: View {
    @EnvironmentObject private var state: BrowserState
    @AppStorage(PasswordManager.enabledKey) private var enabled = true
    @State private var items: [KeychainStore.Item] = []
    @State private var neverSave: [String] = []
    @State private var search = ""
    @State private var copied: String?
    @State private var confirmDelete = false

    private var filtered: [KeychainStore.Item] {
        let needle = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else { return items }
        return items.filter { $0.server.lowercased().contains(needle) || $0.account.lowercased().contains(needle) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Offer to save passwords and fill them in sign-in forms", isOn: $enabled)
            Text("Passwords are stored in your macOS login Keychain. A small script in an isolated content world (invisible to pages) notices sign-ins and lists your saved accounts under sign-in fields; a password reaches a page only when you pick an account, and only on the site it was saved for. Turning this off removes the script from pages you load afterwards.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            TextField("Search passwords", text: $search)
                .textFieldStyle(.roundedBorder)

            List(filtered) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.server)
                        Text(item.account.isEmpty ? "(no username)" : item.account)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(copied == item.id ? "Copied" : "Copy Password") { copy(item) }
                        .buttonStyle(.borderless)
                    Button {
                        KeychainStore.delete(item)
                        reload()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Delete this password")
                }
            }
            .overlay {
                if filtered.isEmpty {
                    Text(items.isEmpty ? "No saved passwords." : "No matches.").foregroundStyle(.secondary)
                }
            }

            if !neverSave.isEmpty {
                Text("Never saved for")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(neverSave, id: \.self) { host in
                            Button {
                                state.passwords.allowSaving(for: host)
                                reload()
                            } label: {
                                Label(host, systemImage: "xmark.circle.fill")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("Offer to save passwords on \(host) again")
                        }
                    }
                }
            }

            HStack {
                Button("Refresh") { reload() }
                Spacer()
                Button("Delete All Passwords…", role: .destructive) { confirmDelete = true }
                    .disabled(items.isEmpty)
            }
            Text("Copied passwords are cleared from the clipboard after 60 seconds.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .onAppear(perform: reload)
        .onChange(of: enabled) { state.applyPasswordSettings() }
        .confirmationDialog("Delete all passwords ArcX saved or imported into the Keychain?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                KeychainStore.deleteAll()
                reload()
            }
        }
    }

    private func reload() {
        items = KeychainStore.listAll()
        neverSave = state.passwords.neverSaveHosts
    }

    private func copy(_ item: KeychainStore.Item) {
        guard let password = KeychainStore.password(server: item.server, account: item.account) else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(password, forType: .string)
        let changeCount = pasteboard.changeCount
        copied = item.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            if NSPasteboard.general.changeCount == changeCount {
                NSPasteboard.general.clearContents()
            }
        }
    }
}
