import SwiftUI

/// File › Import from Dia. Same steps as Import from Arc: folder, bookmarks and history, then the
/// optional passwords and cookies behind a confirmation.
struct DiaImportView: View {
    @EnvironmentObject private var state: BrowserState
    @StateObject private var importer = DiaImporter()
    @State private var showingSensitiveConfirmation = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Import from Dia")
                        .font(.title2.weight(.semibold))
                    Text("ArcX reads Dia’s data only from the folder you choose below. Nothing is uploaded anywhere.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("1 · Dia data folder") {
                HStack {
                    Image(systemName: importer.diaFolder == nil ? "folder.badge.questionmark" : "checkmark.circle.fill")
                        .foregroundStyle(importer.diaFolder == nil ? Color.secondary : Color.green)
                    Text(importer.diaFolder?.path ?? "~/Library/Application Support/Dia")
                        .font(.system(.callout, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Choose Dia Folder…") { importer.chooseDiaFolder() }
                }
                Text("ArcX opens ~/Library/Application Support/Dia, where Dia usually keeps its data. If your Dia data is elsewhere, choose the folder that contains “User Data”.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if importer.profiles.count > 1 {
                    ForEach(importer.profiles) { profile in
                        Toggle(isOn: Binding(
                            get: { importer.selectedProfiles.contains(profile.folder) },
                            set: { on in
                                if on { importer.selectedProfiles.insert(profile.folder) } else { importer.selectedProfiles.remove(profile.folder) }
                            })) {
                            Text(profile.displayName == profile.folder ? profile.folder : "\(profile.displayName) (\(profile.folder))")
                        }
                    }
                }
            }

            Section("2 · Bookmarks & history") {
                Toggle("Bookmarks", isOn: $importer.includeBookmarks)
                Toggle("History (database is copied first, so Dia can stay open)", isOn: $importer.includeHistory)
                Text("They go into the profile of the Space you’re in. Spaces and open tabs can’t be imported.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Import") {
                        Task { await importer.runStandardImport(into: state) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(importer.diaFolder == nil || importer.isWorking || importer.selectedProfiles.isEmpty
                              || !(importer.includeBookmarks || importer.includeHistory))
                }
            }

            Section {
                Text("Decrypts Dia’s saved passwords and cookies using the “\(DiaImporter.keychainItem)” key from your Keychain. macOS will ask for permission.")
                    .font(.callout)
                HStack {
                    Button("Import Passwords & Cookies…") { showingSensitiveConfirmation = true }
                        .disabled(importer.diaFolder == nil || importer.isWorking || importer.selectedProfiles.isEmpty)
                    Spacer()
                    Button("Import Passwords CSV… (safer)") {
                        Task { await importer.importPasswordsCSV() }
                    }
                    .disabled(importer.isWorking)
                }
                Text("Safer alternative: export your passwords from Dia to a CSV file, import it here, then delete the CSV.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } header: {
                Label("3 · Optional, sensitive: passwords & cookies", systemImage: "exclamationmark.shield")
                    .foregroundStyle(.orange)
            }

            if importer.isWorking || importer.status != nil {
                Section("Status") {
                    HStack {
                        if importer.isWorking { ProgressView().controlSize(.small) }
                        Text(importer.status ?? "")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !importer.report.isEmpty {
                Section("Summary") {
                    ForEach(importer.report.imported, id: \.self) { line in
                        Label(line, systemImage: "checkmark.circle")
                            .foregroundStyle(.primary)
                    }
                    ForEach(importer.report.skipped, id: \.self) { line in
                        Label(line, systemImage: "arrow.uturn.right.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(importer.report.errors, id: \.self) { line in
                        Label(line, systemImage: "xmark.octagon")
                            .foregroundStyle(.red)
                    }
                }
            }

            Section("Not imported") {
                ForEach(DiaImporter.notImportable, id: \.self) { line in
                    Text("• " + line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 560, minHeight: 600)
        .sheet(isPresented: $showingSensitiveConfirmation) {
            SensitiveImportConfirmation(browser: "Dia", keychainItem: DiaImporter.keychainItem) { passwords, cookies in
                Task { await importer.runSensitiveImport(into: state, passwords: passwords, cookies: cookies) }
            }
        }
    }
}
