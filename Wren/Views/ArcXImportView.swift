import SwiftUI

/// File › Import from ArcX: for people who used Wren when it was called ArcX.
struct ArcXImportView: View {
    @EnvironmentObject private var state: BrowserState

    var body: some View {
        ArcXImportContent(importer: state.arcxImporter)
    }
}

private struct ArcXImportContent: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var importer: ArcXImporter
    @State private var confirmingCookies = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Import from ArcX")
                        .font(.title2.weight(.semibold))
                    Text("ArcX is the old name of this app. Its data stays in its own folder, so point Wren at it once. Wren only reads it, and nothing is uploaded anywhere.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("1 · ArcX data folder") {
                HStack {
                    Image(systemName: importer.folder == nil ? "folder.badge.questionmark" : "checkmark.circle.fill")
                        .foregroundStyle(importer.folder == nil ? Color.secondary : Color.green)
                    Text(importer.folder?.path ?? "~/Library/Containers/local.arcx.browser/…/ArcX")
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose ArcX Folder…") { importer.chooseFolder() }
                }
                Text("Wren opens ArcX’s folder for you. Click “Use This Folder”. If it isn’t there, ArcX was never run on this Mac.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if importer.folder != nil {
                    Text("Found \(importer.payload.session?.spaces.count ?? 0) spaces, \(importer.payload.bookmarks.count) bookmarks and \(importer.payload.history.count) history entries.")
                        .font(.callout)
                }
            }

            Section("2 · What to bring across") {
                Toggle("Spaces, pinned tabs, open tabs and favorites", isOn: $importer.includeSpaces)
                Toggle("Bookmarks", isOn: $importer.includeBookmarks)
                Toggle("History", isOn: $importer.includeHistory)
                Text("Spaces with the same name are merged, and anything already in Wren is skipped, so it’s safe to import twice.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Import") { importer.runImport(into: state) }
                        .buttonStyle(.borderedProminent)
                        .disabled(importer.folder == nil || importer.isWorking
                                  || !(importer.includeSpaces || importer.includeBookmarks || importer.includeHistory))
                }
            }

            Section {
                Text("Copies the logins ArcX saved into Wren. They live in your Keychain, so macOS asks permission for each one. Choose “Always Allow” to stop it asking again. Nothing is written to a file.")
                    .font(.callout)
                HStack {
                    Spacer()
                    Button("Import ArcX Passwords…") { Task { await importer.importPasswords() } }
                        .disabled(importer.isWorking)
                }
            } header: {
                Label("3 · Saved passwords", systemImage: "key")
            }

            Section {
                Text("Copies the cookies ArcX kept, so sites stay signed in. Cookies can sign in as you, so only continue on your own Mac. Do step 1 first, so Wren knows ArcX’s profiles.")
                    .font(.callout)
                HStack {
                    Image(systemName: importer.webKitFolder == nil ? "folder.badge.questionmark" : "checkmark.circle.fill")
                        .foregroundStyle(importer.webKitFolder == nil ? Color.secondary : Color.green)
                    Text(importer.webKitFolder?.path ?? "~/Library/Containers/local.arcx.browser/…/WebKit")
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose WebKit Folder…") { importer.chooseWebKitFolder() }
                }
                HStack {
                    Spacer()
                    Button("Import ArcX Cookies…") { confirmingCookies = true }
                        .disabled(importer.isWorking || importer.webKitFolder == nil || importer.folder == nil)
                }
            } header: {
                Label("4 · Website logins (cookies)", systemImage: "exclamationmark.shield")
                    .foregroundStyle(.orange)
            }

            if let status = importer.status {
                Section("Status") {
                    Text(status).foregroundStyle(.secondary)
                }
            }

            if !importer.report.isEmpty {
                Section("Summary") {
                    ForEach(importer.report.imported, id: \.self) { Label($0, systemImage: "checkmark.circle") }
                    ForEach(importer.report.skipped, id: \.self) {
                        Label($0, systemImage: "arrow.uturn.right.circle").foregroundStyle(.secondary)
                    }
                }
            }

            Section("Not imported") {
                ForEach(ArcXImporter.notImportable, id: \.self) { line in
                    Text("• " + line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 560, minHeight: 560)
        .confirmationDialog("Import ArcX’s cookies?", isPresented: $confirmingCookies, titleVisibility: .visible) {
            Button("Import Cookies") { Task { await importer.importCookies(into: state) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Wren will read ArcX’s cookie files and add them to your Wren profiles. Nothing is uploaded.")
        }
    }
}
