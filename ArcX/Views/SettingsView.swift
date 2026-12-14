import SwiftUI
import AppKit

struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ProfilesSettingsView()
                .tabItem { Label("Profiles", systemImage: "person.2") }
            PrivacySettingsView()
                .tabItem { Label("Privacy", systemImage: "hand.raised") }
            ExtensionsSettingsView()
                .tabItem { Label("Extensions", systemImage: "puzzlepiece.extension") }
            ImportSettingsView()
                .tabItem { Label("Import", systemImage: "square.and.arrow.down") }
            PasswordsSettingsView()
                .tabItem { Label("Passwords", systemImage: "key") }
            PasskeysSettingsView()
                .tabItem { Label("Passkeys", systemImage: "person.badge.key") }
            ScreenTimeSettingsView()
                .tabItem { Label("Screen Time", systemImage: "hourglass") }
            FocusSettingsView()
                .tabItem { Label("Focus", systemImage: "scope") }
            BriefingSettingsView()
                .tabItem { Label("Briefing", systemImage: "sun.horizon") }
            DeveloperSettingsView()
                .tabItem { Label("Developer", systemImage: "hammer") }
        }
        .frame(width: 780, height: 560)
    }
}

private struct GeneralSettingsView: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.openWindow) private var openWindow
    @AppStorage(TabSleepManager.minutesKey) private var sleepMinutes = TabSleepManager.defaultMinutes
    @AppStorage(SearchEngine.defaultsKey) private var searchEngine = SearchEngine.google.rawValue
    @AppStorage(BrowserState.archiveHoursKey) private var archiveHours = BrowserState.defaultArchiveHours
    @AppStorage(BrowserState.peekFromPinnedKey) private var peekFromPinned = true
    @AppStorage(BrowserState.autoPictureInPictureKey) private var autoPictureInPicture = true
    @AppStorage(DS.Sidebar.widthKey) private var sidebarWidth = DS.Sidebar.defaultWidth

    private let options: [(String, Int)] = [
        ("1 minute", 1), ("5 minutes", 5), ("10 minutes", 10), ("15 minutes", 15),
        ("30 minutes", 30), ("1 hour", 60), ("2 hours", 120), ("Never", 0)
    ]

    var body: some View {
        Form {
            DefaultBrowserSection()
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
                Text("Pinned tabs are never archived. Archived tabs are kept in the Library (the archive button at the bottom of the sidebar) and under History › Archived, where you can reopen them.")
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
                LabeledContent("Sidebar width") {
                    HStack {
                        Slider(value: $sidebarWidth, in: DS.Sidebar.minWidth...DS.Sidebar.maxWidth) {
                            EmptyView()
                        } minimumValueLabel: {
                            Text("Thin")
                        } maximumValueLabel: {
                            Text("Wide")
                        }
                        Button("Reset") { sidebarWidth = DS.Sidebar.defaultWidth }
                            .disabled(sidebarWidth == DS.Sidebar.defaultWidth)
                    }
                }
                Text("You can also drag the sidebar's right edge. Double-click the edge to reset.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Swipe with two fingers over the sidebar to switch spaces.")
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
    @State private var siteZoomCount = SiteZoom.levels.count

    var body: some View {
        Form {
            Section("Content blocking") {
                Toggle("Block common ads and trackers", isOn: $blockerEnabled)
                BlockerStatus(blocker: state.contentBlocker)
                AllowedAdSites(blocker: state.contentBlocker)
                Text("Uses WebKit’s compiled content rule lists (WKContentRuleList). Blocking happens inside WebKit — no JavaScript is injected into pages.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Website data") {
                if let profile = state.currentProfile {
                    LabeledContent("Current profile", value: profile.name)
                    Button(clearing ? "Clearing…" : "Clear Cookies & Website Data for “\(profile.name)”") {
                        clearing = true
                        Task {
                            await state.clearWebsiteData(for: profile)
                            clearing = false
                            cleared = "Cleared website data for \(profile.name)."
                        }
                    }
                    .disabled(clearing)
                }
                if let cleared {
                    Text(cleared).font(.caption).foregroundStyle(.secondary)
                }
                Text("Every profile has its own isolated, persistent cookie and storage container. Manage profiles in Settings › Profiles.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section("Zoom") {
                LabeledContent("Sites with their own zoom", value: "\(siteZoomCount)")
                Button("Reset Zoom on All Sites") {
                    SiteZoom.resetAll()
                    siteZoomCount = 0
                }
                .disabled(siteZoomCount == 0)
                Text("ArcX remembers the zoom you choose for each site (⌘= / ⌘- / ⌘0).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { siteZoomCount = SiteZoom.levels.count }
        .onChange(of: blockerEnabled) {
            state.applyContentBlocker()
        }
    }
}

/// Lists every profile with the spaces that use it. Profiles are created, renamed and deleted
/// here; which profile a space uses is chosen in that space's settings.
private struct ProfilesSettingsView: View {
    @EnvironmentObject private var state: BrowserState
    @State private var editing: ProfileEdit?
    @State private var profileToDelete: Profile?

    /// The create / rename prompt: `profile == nil` creates a new profile.
    private struct ProfileEdit: Identifiable {
        let id = UUID()
        var profile: Profile?
        var name: String
    }

    var body: some View {
        Form {
            Section {
                ForEach(state.profiles) { profile in
                    ProfileRow(profile: profile,
                               spaces: state.spaces(using: profile),
                               isCurrent: profile.id == state.currentProfile?.id,
                               canDelete: state.canDeleteProfile(profile),
                               rename: { editing = ProfileEdit(profile: profile, name: profile.name) },
                               delete: { profileToDelete = profile })
                }
            } header: {
                HStack {
                    Text("Profiles")
                    Spacer()
                    Button {
                        editing = ProfileEdit(profile: nil, name: "")
                    } label: {
                        Label("New Profile…", systemImage: "plus")
                    }
                    .accessibilityIdentifier("new-profile-button")
                }
            } footer: {
                Text("Each profile keeps its own cookies, logins, website storage, cache and history. A space uses one profile, and several spaces can share one. Switching spaces switches the profile. To move a space to another profile, right-click it in the sidebar and choose Space Settings…. A profile can only be deleted once no space uses it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { edit in
            ProfileNameSheet(title: edit.profile == nil ? "New Profile" : "Rename Profile",
                             actionTitle: edit.profile == nil ? "Create" : "Rename",
                             name: edit.name) { name in
                if let profile = edit.profile {
                    state.renameProfile(profile, to: name)
                } else {
                    state.addProfile(name: name)
                }
            }
        }
        .alert("Delete the profile “\(profileToDelete?.name ?? "")”?", isPresented: Binding(
            get: { profileToDelete != nil },
            set: { if !$0 { profileToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let profile = profileToDelete { state.deleteProfile(profile) }
                profileToDelete = nil
            }
            Button("Cancel", role: .cancel) { profileToDelete = nil }
        } message: {
            Text("Its cookies, logins, website data and history will be removed. This can’t be undone.")
        }
    }
}

private struct ProfileRow: View {
    @ObservedObject var profile: Profile
    let spaces: [Space]
    let isCurrent: Bool
    let canDelete: Bool
    let rename: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(profile.name)
                    if isCurrent {
                        Text("Current")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                Text(spaces.isEmpty ? "Not used by any space" : "Used by " + spaces.map { $0.name }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button("Rename…", action: rename)
                .buttonStyle(.borderless)
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .disabled(!canDelete)
            .help(canDelete ? "Delete this profile"
                  : spaces.isEmpty ? "The last profile can’t be deleted."
                  : "In use by a space. Move those spaces to another profile first.")
        }
        .accessibilityIdentifier("profile-\(profile.name)")
    }
}

private struct ProfileNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let actionTitle: String
    @State var name: String
    let commit: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title2.weight(.semibold))
            TextField("Profile name", text: $name)
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(actionTitle, action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22)
        .frame(width: 340)
    }

    private func save() {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        commit(name)
        dismiss()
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


/// Settings › General › Default browser: shows whether ArcX opens web links, and asks macOS to make it so.
private struct DefaultBrowserSection: View {
    @State private var isDefault = DefaultBrowser.isDefault
    @State private var message: String?

    var body: some View {
        Section {
            LabeledContent("Opens web links") {
                Text(isDefault ? "ArcX" : "Another browser").foregroundStyle(isDefault ? .green : .secondary)
            }
            if !isDefault {
                Button("Make ArcX the Default Browser") {
                    Task {
                        message = await DefaultBrowser.makeDefault()
                        isDefault = DefaultBrowser.isDefault
                    }
                }
                .accessibilityIdentifier("make-default-browser")
            }
            if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
        } header: { Text("Default browser") } footer: {
            Text("macOS asks you to confirm. Links you click in other apps then open in ArcX as new tabs. For this to stick, keep ArcX in your Applications folder.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear { isDefault = DefaultBrowser.isDefault }
    }
}

/// Sites where Tools › Allow Ads on This Site turned blocking off, each with a way to block again.
private struct AllowedAdSites: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var blocker: ContentBlocker

    var body: some View {
        if blocker.allowedSites.isEmpty {
            Text("If a site breaks, use Tools › Allow Ads on This Site.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            ForEach(blocker.allowedSites, id: \.self) { site in
                LabeledContent("Ads allowed on \(site)") {
                    Button("Block Again") {
                        Task {
                            let old = await blocker.setAllowed(site, false)
                            state.applyContentBlocker(replacing: old)
                        }
                    }
                }
            }
        }
    }
}

struct PasskeysSettingsView: View {
    @State private var passkeys: [Passkey] = []
    @State private var confirmDelete: Passkey?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if PasskeyManager.systemPasskeysAvailable {
                Text("This build of ArcX can use your iCloud Keychain passkeys directly, through WebKit. Passkeys ArcX created earlier are listed below.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("ArcX creates and uses passkeys itself, stored on this Mac (in the Secure Enclave where available) and confirmed with Touch ID or your Mac’s password. They work only in ArcX: passkeys in iCloud Keychain or on your phone can’t be used here, so add a new passkey in a site’s security settings while signed in with ArcX.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            List(passkeys) { passkey in
                HStack {
                    Image(systemName: "person.badge.key.fill")
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(passkey.rpID)
                        Text(passkey.userName.isEmpty ? passkey.displayName : passkey.userName)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(passkey.created, style: .date)
                        .font(.caption).foregroundStyle(.secondary)
                    Button {
                        confirmDelete = passkey
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Delete this passkey")
                }
            }
            .overlay {
                if passkeys.isEmpty {
                    Text("No passkeys yet.").foregroundStyle(.secondary)
                }
            }

            Text("Deleting a passkey here doesn’t remove it from the website’s account. Remove it in the site’s security settings too.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .onAppear(perform: reload)
        .confirmationDialog("Delete the passkey for \(confirmDelete?.rpID ?? "")?",
                            isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let passkey = confirmDelete { PasskeyStore.delete(passkey) }
                confirmDelete = nil
                reload()
            }
        } message: {
            Text("You won’t be able to sign in with it in ArcX anymore.")
        }
    }

    private func reload() {
        passkeys = PasskeyStore.all()
    }
}
