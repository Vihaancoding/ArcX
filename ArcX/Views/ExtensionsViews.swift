import SwiftUI
import AppKit

/// Puzzle-piece button in the toolbar: lists extensions' actions for the current tab.
/// Hidden until an extension is installed.
struct ExtensionsButton: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var extensions: ExtensionManager

    var body: some View {
        if !extensions.installed.isEmpty {
            let items = extensions.toolbarItems(for: state.selectedTab)
            Menu {
                ForEach(items) { item in
                    Button {
                        extensions.performAction(item.id, tab: state.selectedTab)
                    } label: {
                        Label {
                            Text(item.badge.isEmpty ? item.name : "\(item.name)  ·  \(item.badge)")
                        } icon: {
                            if let icon = item.icon {
                                Image(nsImage: icon)
                            } else {
                                Image(systemName: "puzzlepiece.extension")
                            }
                        }
                    }
                    .disabled(!item.isEnabled)
                }
                if items.isEmpty {
                    Text("No extensions are turned on")
                }
                Divider()
                Button { extensions.chooseAndInstall() } label: { Label("Add Extension…", systemImage: "plus") }
                SettingsLink { Label("Manage Extensions…", systemImage: "gearshape") }
            } label: {
                Image(systemName: items.contains { !$0.badge.isEmpty } ? "puzzlepiece.extension.fill" : "puzzlepiece.extension")
                    .font(.system(size: DS.Icon.toolbar, weight: .medium))
                    .frame(width: DS.Sidebar.iconButton, height: DS.Sidebar.iconButton)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(DS.Palette.textSecondary)
            .background(ExtensionPopupAnchor(extensions: extensions))
            .help("Extensions")
            .accessibilityLabel("Extensions")
            .id(extensions.actionsVersion)
        }
    }
}

/// An invisible AppKit view behind the extensions button; action popups (NSPopover) hang from it.
private struct ExtensionPopupAnchor: NSViewRepresentable {
    let extensions: ExtensionManager

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        Task { @MainActor in extensions.anchorView = view }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if view.window != nil { extensions.anchorView = view }
    }
}

struct ExtensionsSettingsView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        ExtensionsSettingsList(extensions: state.extensions)
    }
}

private struct ExtensionsSettingsList: View {
    @ObservedObject var extensions: ExtensionManager
    @State private var confirmRemove: InstalledExtension?

    var body: some View {
        Form {
            if !ExtensionManager.isSupported {
                Section {
                    Text("Extensions need macOS 15.4 or later. Update macOS to use them in ArcX.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    if extensions.installed.isEmpty {
                        Text("No extensions yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(extensions.installed) { item in
                        ExtensionRow(item: item, info: extensions.info[item.id]) { enabled in
                            extensions.setEnabled(enabled, for: item)
                        } onRemove: {
                            confirmRemove = item
                        }
                    }
                } header: {
                    HStack {
                        Text("Installed")
                        Spacer()
                        if extensions.isInstalling { ProgressView().controlSize(.small) }
                        Button("Add Extension…") { extensions.chooseAndInstall() }
                            .disabled(extensions.isInstalling)
                    }
                }
                if let error = extensions.installError {
                    Section {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                Section("How it works") {
                    Text("ArcX runs web extensions with WebKit’s own extension engine, the one Safari uses. Most Chrome extensions work: content scripts, background service workers, toolbar popups, tabs, storage and messaging.")
                    Text("Add an **unpacked folder** (Chrome › Extensions › Developer mode, or a GitHub download with manifest.json), a **.zip** or **.crx** file, or an **app that contains a Safari extension**. Chrome-only APIs and native messaging (password managers’ desktop apps) aren’t available.")
                    Text("Open an extension from the puzzle-piece button next to Back and Forward. Right-click an extension popup and choose Inspect Element to debug it.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog("Remove “\(confirmRemove?.name ?? "")”?", isPresented: Binding(
            get: { confirmRemove != nil },
            set: { if !$0 { confirmRemove = nil } }
        )) {
            Button("Remove", role: .destructive) {
                if let item = confirmRemove { extensions.remove(item) }
                confirmRemove = nil
            }
        } message: {
            Text("Its files are deleted from ArcX.")
        }
    }
}

private struct ExtensionRow: View {
    let item: InstalledExtension
    let info: ExtensionInfo?
    let onToggle: (Bool) -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if let icon = info?.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "puzzlepiece.extension").resizable().scaledToFit().foregroundStyle(.secondary)
                }
            }
            .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(info?.name ?? item.name).fontWeight(.medium)
                    if let version = info?.version {
                        Text(version).font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let summary = info?.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                ForEach(info?.errors ?? [], id: \.self) { error in
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(info?.isLoaded == true ? Color.orange : Color.red)
                        .lineLimit(3)
                }
                Button("Remove", role: .destructive, action: onRemove)
                    .buttonStyle(.link)
                    .font(.caption)
            }
            Spacer()
            Toggle("Enabled", isOn: Binding(get: { item.enabled }, set: onToggle))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, 2)
    }
}
