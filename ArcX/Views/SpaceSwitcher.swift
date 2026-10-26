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

/// Bottom space bar: library (downloads, history and archive) on the left, one icon per space
/// in the center (with a sliding active pill and drop targets for moving tabs between spaces),
/// and "new space" on the right.
struct SpaceBar: View {
    @EnvironmentObject private var state: BrowserState
    @EnvironmentObject private var downloads: DownloadManager
    @Namespace private var indicator
    @State private var spaceToDelete: Space?
    @State private var showingDownloads = false

    var body: some View {
        HStack(spacing: DS.Spacing.xxs) {
            ToolbarIconButton(systemName: "books.vertical", help: "Library") {
                showingDownloads.toggle()
            }
            .overlay(alignment: .topTrailing) {
                if downloads.hasActiveDownloads {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                        .offset(x: -4, y: 4)
                        .allowsHitTesting(false)
                }
            }
            .popover(isPresented: $showingDownloads, arrowEdge: .top) {
                DownloadsView()
                    .environmentObject(downloads)
            }

            Spacer(minLength: DS.Spacing.xxs)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: DS.Spacing.xxs) {
                    ForEach(Array(state.spaces.enumerated()), id: \.element.id) { index, space in
                        SpaceButton(space: space,
                                    isSelected: space.id == state.currentSpace?.id,
                                    index: index,
                                    indicator: indicator) {
                            state.selectSpace(space)
                        }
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
            .fixedSize(horizontal: state.spaces.count <= 6, vertical: false)
            .animation(DS.Motion.space, value: state.currentSpace?.id)

            Spacer(minLength: DS.Spacing.xxs)

            ToolbarIconButton(systemName: "plus", help: "New Space") {
                state.spaceSheet = .create
            }
        }
        .padding(.horizontal, DS.Sidebar.gap - 4)
        .padding(.vertical, DS.Sidebar.gap - 2)
        .sheet(item: $state.spaceSheet) { sheet in
            SpaceEditorView(sheet: sheet)
                .environmentObject(state)
        }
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
            SpaceIconView(icon: space.icon, color: isSelected ? DS.Palette.textPrimary : DS.Palette.textSecondary, size: 12)
                .frame(width: 30, height: DS.Sidebar.iconButton)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous)
                            .fill(DS.Palette.sidebarActive)
                            .matchedGeometryEffect(id: "active-space", in: indicator)
                    } else if hovering || dropTargeted {
                        RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous)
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
        .accessibilityIdentifier("space-\(space.name)")
        .animation(DS.Motion.hover, value: hovering)
        .animation(DS.Motion.standard, value: dropTargeted)
    }
}

struct SpaceIconView: View {
    let icon: String
    let color: Color
    var size: CGFloat = 13

    var body: some View {
        if SpaceIcon.isSymbol(icon) {
            Image(systemName: icon)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
        } else {
            Text(icon)
                .font(.system(size: size + 1))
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
        VStack(alignment: .leading, spacing: 16) {
            Text(isEditing ? "Space Settings" : "New Space")
                .font(.title2.weight(.semibold))

            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .accessibilityIdentifier("space-name-field")

            VStack(alignment: .leading, spacing: 8) {
                Text("Color").font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach(Space.palette, id: \.self) { hex in
                        Circle()
                            .fill(Color(hex: hex) ?? .gray)
                            .frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: colorHex == hex ? 2 : 0))
                            .onTapGesture { colorHex = hex }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Icon").font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 6), count: 8), spacing: 6) {
                    ForEach(Self.symbols, id: \.self) { symbol in
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color(hex: colorHex) ?? .accentColor)
                            .frame(width: 30, height: 30)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(icon == symbol && emoji.isEmpty ? Color.primary.opacity(0.14) : Color.primary.opacity(0.04))
                            )
                            .onTapGesture {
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

            VStack(alignment: .leading, spacing: 8) {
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
        .padding(22)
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

struct DownloadsView: View {
    @EnvironmentObject private var downloads: DownloadManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                openWindow(id: "history")
            } label: {
                Label("History & Archive", systemImage: "clock")
            }
            .buttonStyle(.borderless)
            Divider()
            HStack {
                Text("Downloads").font(.headline)
                Spacer()
                Button("Clear") { downloads.clearInactive() }
                    .buttonStyle(.borderless)
                    .disabled(downloads.items.allSatisfy { $0.isActive })
            }
            if downloads.items.isEmpty {
                Text("No downloads yet.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(downloads.items) { item in
                            DownloadRow(item: item)
                        }
                    }
                }
                .frame(maxHeight: 320)
            }
        }
        .padding(14)
        .frame(width: 340)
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
