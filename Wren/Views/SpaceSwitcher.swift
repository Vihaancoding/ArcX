import SwiftUI
import AppKit

enum SpaceSheet: Identifiable {
    case create
    case edit(Space)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let space): return space.id.uuidString
        }
    }
}

enum LibrarySection: String, CaseIterable, Identifiable {
    case downloads = "Downloads"
    case archive = "Archive"
    var id: String { rawValue }
}

/// Which Library button is presenting the popover.
enum LibraryAnchor {
    case sidebar, toolbar
}

/// Opens the Library popover (downloads and archived tabs). One in the sidebar's space bar and
/// one in the compact toolbar, so the archive stays reachable with the sidebar hidden.
struct LibraryButton: View {
    @EnvironmentObject private var state: BrowserState
    @EnvironmentObject private var downloads: DownloadManager
    let anchor: LibraryAnchor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dropIcon = false
    @State private var showCheck = false
    @State private var bounce = false
    @State private var dropToken = 0
    @State private var checkToken = 0

    var body: some View {
        ToolbarIconButton(systemName: "archivebox", help: "Archive and Downloads") {
            state.libraryAnchor = state.libraryAnchor == anchor ? nil : anchor
        }
        .scaleEffect(bounce ? 0.86 : 1)
        .overlay {
            // Progress ring around the button while something downloads.
            if downloads.hasActiveDownloads {
                Circle()
                    .trim(from: 0, to: max(0.05, downloads.overallFraction))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(2)
                    .animation(.linear(duration: 0.25), value: downloads.overallFraction)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            // A file drops into the button when a download starts.
            if dropIcon {
                Image(systemName: "arrow.down.doc.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .transition(.asymmetric(
                        insertion: .offset(y: -26).combined(with: .opacity),
                        removal: .scale(scale: 0.3).combined(with: .opacity)))
                    .allowsHitTesting(false)
            }
        }
        .overlay {
            // A check pops when a download finishes.
            if showCheck {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.green, Color(nsColor: .windowBackgroundColor))
                    .transition(.scale(scale: 0.3).combined(with: .opacity))
                    .allowsHitTesting(false)
            }
        }
        .animation(.easeOut(duration: 0.2), value: downloads.hasActiveDownloads)
        .onChange(of: downloads.startedCount) { _, _ in playDrop() }
        .onChange(of: downloads.finishedCount) { _, _ in playCheck() }
        .popover(isPresented: Binding(
            get: { state.libraryAnchor == anchor },
            set: { if !$0 && state.libraryAnchor == anchor { state.libraryAnchor = nil } }
        ), arrowEdge: anchor == .sidebar ? .top : .bottom) {
            LibraryView()
                .environmentObject(state)
                .environmentObject(downloads)
        }
        .accessibilityIdentifier("library-button")
    }

    /// Download started: the file icon drops in, then the button gives a small bounce.
    private func playDrop() {
        guard !reduceMotion else { return }
        dropToken += 1
        let token = dropToken
        withAnimation(.easeIn(duration: 0.4)) { dropIcon = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard token == dropToken else { return }
            withAnimation(.easeOut(duration: 0.15)) { dropIcon = false }
            withAnimation(.spring(response: 0.2, dampingFraction: 0.5)) { bounce = true }
            try? await Task.sleep(nanoseconds: 120_000_000)
            withAnimation(.spring(response: 0.3, dampingFraction: 0.55)) { bounce = false }
        }
    }

    /// Download finished: a green check pops over the button for a moment.
    private func playCheck() {
        guard !reduceMotion else { return }
        checkToken += 1
        let token = checkToken
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { showCheck = true }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard token == checkToken else { return }
            withAnimation(.easeOut(duration: 0.2)) { showCheck = false }
        }
    }
}

/// Shown once a proxy address is set: switches the proxy on and off.
struct ProxyButton: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        ToolbarIconButton(systemName: state.proxySettings.enabled ? "network" : "network.slash",
                          help: state.proxySettings.enabled ? "Proxy on: \(state.proxySettings.summary)" : "Proxy off") {
            state.toggleProxy()
        }
        .overlay(alignment: .topTrailing) {
            if state.proxySettings.enabled {
                Circle().fill(Color.green).frame(width: 6, height: 6).offset(x: -4, y: 4).allowsHitTesting(false)
            }
        }
        .accessibilityIdentifier("proxy-button")
    }
}

/// Bottom space bar: library (downloads and archive) on the left, one icon per space in the
/// center (with a sliding active pill and drop targets for moving tabs between spaces), and
/// "new space" on the right.
struct SpaceBar: View {
    @EnvironmentObject private var state: BrowserState
    @Namespace private var indicator
    @State private var spaceToDelete: Space?

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            LibraryButton(anchor: .sidebar)
            if state.proxySettings.isUsable { ProxyButton() }

            spaceStrip

            ToolbarIconButton(systemName: "plus", help: "New Space") {
                state.spaceSheet = .create
            }
        }
        .padding(.horizontal, DS.Sidebar.gap - 4)
        .padding(.vertical, DS.Sidebar.gap - 2)
        // The Space editor sheet lives on the window (BrowserWindowView), so it shows even with the
        // sidebar hidden. This alert stays here: with the sidebar auto-hidden it is only an overlay
        // that closes when the pointer leaves it, so it is held open while the alert is up.
        .holdsSidebarOpen("space-delete", while: spaceToDelete != nil)
        .alert("Delete “\(spaceToDelete?.name ?? "")”?", isPresented: Binding(
            get: { spaceToDelete != nil },
            set: { if !$0 { spaceToDelete = nil } }
        )) {
            Button("Delete", role: .destructive) {
                if let space = spaceToDelete { state.deleteSpace(space) }
                spaceToDelete = nil
            }
            Button("Cancel", role: .cancel) { spaceToDelete = nil }
        } message: {
            Text("Its tabs will be closed. Its profile, with its cookies and website data, stays. This can’t be undone.")
        }
    }

    /// The spaces sit centered while they fit between Library and "+". Beyond that they scroll
    /// (following the current space) instead of being measured at full width, which used to push
    /// the "+" button out of the sidebar at around six spaces.
    private var spaceStrip: some View {
        ViewThatFits(in: .horizontal) {
            spaceRow
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { spaceRow }
                    .horizontalEdgeFade()
                    .onAppear {
                        if let id = state.currentSpace?.id { proxy.scrollTo(id, anchor: .center) }
                    }
                    .onChange(of: state.currentSpace?.id) { _, id in
                        if let id { withAnimation(DS.Motion.space) { proxy.scrollTo(id, anchor: .center) } }
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(DS.Motion.space, value: state.currentSpace?.id)
    }

    private var spaceRow: some View {
        HStack(spacing: DS.Spacing.xxs) {
            ForEach(Array(state.spaces.enumerated()), id: \.element.id) { index, space in
                SpaceButton(space: space,
                            isSelected: space.id == state.currentSpace?.id,
                            index: index,
                            indicator: indicator) {
                    state.selectSpace(space)
                }
                .id(space.id)
                .contextMenu {
                    Button { state.spaceSheet = .edit(space) } label: { Label("Space Settings…", systemImage: "gearshape") }
                    Button {
                        let profile = state.profile(for: space)
                        Task { await state.clearWebsiteData(for: profile) }
                    } label: {
                        Label("Clear “\(state.profile(for: space).name)” Website Data", systemImage: "trash")
                    }
                    Divider()
                    Button(role: .destructive) { spaceToDelete = space } label: {
                        Label("Delete Space…", systemImage: "minus.circle")
                    }
                    .disabled(state.spaces.count < 2)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

private struct SpaceButton: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var space: Space
    let isSelected: Bool
    let index: Int
    let indicator: Namespace.ID
    let action: () -> Void
    @State private var hovering = false
    @State private var dropTargeted = false

    var body: some View {
        Button(action: action) {
            SpaceIconView(icon: space.icon, color: isSelected ? DS.Palette.textPrimary : DS.Palette.textSecondary,
                          size: DS.Icon.toolbar)
                .frame(width: DS.Sidebar.iconButton, height: DS.Sidebar.iconButton)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                            .fill(DS.Palette.sidebarActive)
                            .matchedGeometryEffect(id: "active-space", in: indicator)
                    } else if hovering || dropTargeted {
                        RoundedRectangle(cornerRadius: DS.Radius.control, style: .continuous)
                            .fill(dropTargeted ? space.color.opacity(0.22) : DS.Palette.sidebarHover)
                    }
                }
                .scaleEffect(dropTargeted ? 1.12 : 1)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(index < 9 ? "\(space.name)  ⌃\(index + 1)\n\(state.profile(for: space).name) profile"
                        : "\(space.name)\n\(state.profile(for: space).name) profile")
        .onHover { hovering = $0 }
        .sidebarDrop("space-\(space.name)", isTargeted: $dropTargeted) { item in
            // Lands at the top of that space's Today list.
            TabDrag.place(item, state: state, space: space, pinned: false, before: space.tabs.first)
        }
        .accessibilityLabel(space.name)
        .accessibilityIdentifier("space-\(space.name)")
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.standard, value: dropTargeted)
    }
}

/// A space's icon: an SF Symbol or an emoji, both sized so they read as the same glyph size
/// beside the toolbar buttons (a 13pt emoji is optically larger than a 13pt symbol, so it is
/// set one point smaller).
struct SpaceIconView: View {
    let icon: String
    let color: Color
    var size: CGFloat = DS.Icon.toolbar

    var body: some View {
        if SpaceIcon.isSymbol(icon) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(color)
        } else {
            Text(icon)
                .font(.system(size: size - 1))
        }
    }
}

struct SpaceEditorView: View {
    @EnvironmentObject private var state: BrowserState
    @Environment(\.dismiss) private var dismiss
    let sheet: SpaceSheet

    @State private var name = ""
    @State private var colorHex = Space.palette[0]
    @State private var icon = Space.icons[0]
    @State private var emoji = ""
    /// nil = "Create New Profile…".
    @State private var profileID: UUID?
    @State private var newProfileName = ""
    @State private var confirmDelete = false

    static let symbols = Space.icons + [
        "briefcase.fill", "house.fill", "star.fill", "heart.fill", "book.fill", "gamecontroller.fill",
        "music.note", "cart.fill", "sun.max.fill", "hammer.fill", "airplane", "camera.fill"
    ]

    private var editedSpace: Space? {
        if case .edit(let space) = sheet { return space }
        return nil
    }

    private var isEditing: Bool { editedSpace != nil }

    private var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (profileID != nil || !newProfileName.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.md) {
            Text(isEditing ? "Space Settings" : "New Space")
                .font(.title2.weight(.semibold))

            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("space-name-field")

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text("Color").font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: DS.Spacing.xs) {
                    ForEach(Space.palette, id: \.self) { hex in
                        SwatchButton(color: Color(hex: hex) ?? .gray, isSelected: colorHex == hex, help: hex) {
                            colorHex = hex
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Text("Icon").font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: DS.Spacing.xxs), count: 8),
                          alignment: .leading, spacing: DS.Spacing.xxs) {
                    ForEach(Self.symbols, id: \.self) { symbol in
                        SymbolCell(symbol: symbol, color: Color(hex: colorHex) ?? .accentColor,
                                   isSelected: icon == symbol && emoji.isEmpty) {
                            icon = symbol
                            emoji = ""
                        }
                    }
                }
                HStack {
                    Text("or an emoji:")
                        .foregroundStyle(.secondary)
                    TextField("😀", text: $emoji)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 60)
                }
            }

            VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                Picker("Profile", selection: $profileID) {
                    ForEach(state.profiles) { profile in
                        Text(profile.name).tag(Optional(profile.id))
                    }
                    Divider()
                    Text("Create New Profile…").tag(UUID?.none)
                }
                .accessibilityIdentifier("space-profile-picker")
                if profileID == nil {
                    TextField("New profile name", text: $newProfileName)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityIdentifier("new-profile-name-field")
                }
                Text(profileHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                if let space = editedSpace {
                    Button("Delete Space…", role: .destructive) { confirmDelete = true }
                        .disabled(state.spaces.count < 2)
                        .help(state.spaces.count < 2 ? "The last space can’t be deleted." : "Close this space’s tabs and remove it.")
                        .alert("Delete “\(space.name)”?", isPresented: $confirmDelete) {
                            Button("Delete", role: .destructive) {
                                state.deleteSpace(space)
                                dismiss()
                            }
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("Its tabs will be closed. Its profile, with its cookies and website data, stays. This can’t be undone.")
                        }
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isEditing ? "Save" : "Create") { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canSave)
            }
        }
        .padding(DS.Spacing.xl)
        .frame(width: 400)
        .onAppear(perform: load)
    }

    private var profileHint: String {
        if profileID == nil {
            return "A new profile starts signed out of every website, with its own cookies, storage and history."
        }
        if let space = editedSpace, profileID != space.profileID {
            return "Tabs in this space will reload using the selected profile’s logins and storage."
        }
        return "Tabs in this space use this profile’s logins, cookies, storage and history. Spaces can share a profile."
    }

    private func load() {
        switch sheet {
        case .create:
            name = ""
            colorHex = Space.palette[state.spaces.count % Space.palette.count]
            icon = state.nextSpaceIcon()
            profileID = state.currentProfile?.id ?? state.profiles.first?.id
        case .edit(let space):
            name = space.name
            colorHex = space.colorHex
            if SpaceIcon.isSymbol(space.icon) {
                icon = space.icon
            } else {
                emoji = space.icon
            }
            profileID = space.profileID
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let finalIcon = emoji.isEmpty ? icon : String(emoji.prefix(1))
        let profile: Profile
        if let profileID {
            // The chosen profile may have been deleted in Settings while this sheet was open.
            profile = state.profile(withID: profileID) ?? editedSpace.map { state.profile(for: $0) } ?? state.profiles[0]
        } else {
            profile = state.addProfile(name: newProfileName)
        }
        switch sheet {
        case .create:
            state.addSpace(name: trimmed, colorHex: colorHex, icon: finalIcon, profile: profile)
        case .edit(let space):
            state.updateSpace(space, name: trimmed, colorHex: colorHex, icon: finalIcon, profile: profile)
        }
        dismiss()
    }
}

/// The Library popover: what you downloaded, and the tabs that left the sidebar. The archive
/// lives here (and in History) so a tab that was archived never feels like it vanished.
struct LibraryView: View {
    @EnvironmentObject private var state: BrowserState
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.openWindow) private var openWindow
    @State private var section: LibrarySection = .downloads

    private var recentArchive: [ArchivedTab] {
        Array(state.archivedTabs.reversed().prefix(40))
    }

    var body: some View {
        VStack(spacing: DS.Spacing.sm) {
            Picker("", selection: $section) {
                ForEach(LibrarySection.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch section {
                case .downloads: downloadsList
                case .archive: archiveList
                }
            }
            .frame(height: 260)

            HStack {
                switch section {
                case .downloads:
                    Button("Clear Finished") { downloads.clearInactive() }
                        .disabled(downloads.items.allSatisfy { $0.isActive })
                case .archive:
                    Text("\(state.archivedTabs.count) closed tabs")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(section == .archive ? "Show All Archived…" : "History…") {
                    state.historySection = section == .archive ? .archived : .history
                    state.libraryAnchor = nil
                    openWindow(id: "history")
                }
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(DS.Spacing.md)
        .frame(width: 340)
        .onAppear {
            if let requested = state.libraryRequest {
                section = requested
                state.libraryRequest = nil
            } else if downloads.items.isEmpty && !state.archivedTabs.isEmpty {
                section = .archive
            }
        }
    }

    @ViewBuilder
    private var downloadsList: some View {
        if downloads.items.isEmpty {
            EmptyStateView(symbol: "arrow.down.circle", title: "No downloads yet",
                           message: "Files you download appear here.")
        } else {
            ScrollView {
                VStack(spacing: DS.Spacing.xs) {
                    ForEach(downloads.items) { item in
                        DownloadRow(item: item)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var archiveList: some View {
        if recentArchive.isEmpty {
            EmptyStateView(symbol: "archivebox", title: "No closed tabs",
                           message: "Tabs you close, tidy, clear or leave unused for a while are kept here so you can reopen them. Favorites are not tabs and never appear.")
        } else {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(recentArchive) { item in
                        ArchiveRow(item: item) {
                            state.libraryAnchor = nil
                            state.restoreArchived(item)
                        }
                    }
                }
            }
        }
    }
}

private struct ArchiveRow: View {
    let item: ArchivedTab
    let restore: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: restore) {
            HStack(spacing: DS.Spacing.sm) {
                TabIconView(customIcon: item.customIcon, customIconColor: item.customIconColor,
                            faviconURL: item.faviconURL, pageURL: item.url, size: DS.Sidebar.favicon,
                            fallbackText: item.title)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(DS.Font.body)
                        .foregroundStyle(DS.Palette.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text("\(item.reason?.label ?? "Archived") · \(item.spaceName) · \(item.archivedAt.formatted(.relative(presentation: .named)))")
                        .font(DS.Font.secondary)
                        .foregroundStyle(DS.Palette.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Spacer(minLength: DS.Spacing.xs)
                Text("Restore")
                    .font(DS.Font.secondary)
                    .foregroundStyle(Color.accentColor)
                    .opacity(hovering ? 1 : 0)
            }
            .padding(.horizontal, DS.Spacing.xs)
            .frame(height: 40)
            .background(
                RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous)
                    .fill(hovering ? DS.Palette.itemHover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Reopen in the current space")
        .onHover { hovering = $0 }
        .animation(DS.Motion.hover, value: hovering)
    }
}

private struct DownloadRow: View {
    @EnvironmentObject private var downloads: DownloadManager
    @ObservedObject var item: DownloadItem

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "doc")
                .font(.system(size: 18))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.filename)
                    .lineLimit(1)
                    .truncationMode(.middle)
                switch item.status {
                case .preparing:
                    Text("Preparing…").font(.caption).foregroundStyle(.secondary)
                case .downloading:
                    ProgressView(value: item.fraction)
                        .progressViewStyle(.linear)
                case .finished:
                    Text("Finished").font(.caption).foregroundStyle(.secondary)
                case .failed(let message):
                    Text(message).font(.caption).foregroundStyle(.red).lineLimit(2)
                case .cancelled:
                    Text("Cancelled").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if item.isActive {
                Button {
                    downloads.cancel(item)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Cancel")
            } else if let destination = item.destination, case .finished = item.status {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([destination])
                } label: {
                    Image(systemName: "magnifyingglass.circle.fill")
                }
                .buttonStyle(.borderless)
                .help("Show in Finder")
            }
        }
    }
}
