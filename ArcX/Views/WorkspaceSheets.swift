import SwiftUI

/// Notes for the current page: the ones already written, and an editor for a new or edited one.
struct NoteSheet: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var workspace: WorkspaceStore
    @State var draft: NoteDraft
    @FocusState private var focused: Bool

    var body: some View {
        let existing = workspace.notes(forPage: draft.url, profileID: state.currentProfileID)
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Notes").font(DS.Font.title)
                Text(draft.pageTitle).font(DS.Font.secondary).foregroundStyle(DS.Palette.textSecondary).lineLimit(1)
                Text(draft.url.absoluteString).font(DS.Font.secondary).foregroundStyle(DS.Palette.textTertiary).lineLimit(1)
            }
            if !existing.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        ForEach(existing) { note in
                            HStack(alignment: .top, spacing: DS.Spacing.xs) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(note.text).font(DS.Font.body).textSelection(.enabled)
                                    Text("Edited " + HUDFormat.relative(note.updatedAt))
                                        .font(DS.Font.secondary).foregroundStyle(DS.Palette.textTertiary)
                                }
                                Spacer(minLength: 0)
                                Button("Edit") { draft.editingID = note.id; draft.text = note.text; focused = true }
                                Button("Copy") { copyToPasteboard(note.text) }
                                Button("Delete", role: .destructive) {
                                    workspace.deleteNote(note)
                                    if draft.editingID == note.id { draft.editingID = nil; draft.text = "" }
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(DS.Font.secondary)
                            Divider()
                        }
                    }
                }
                .frame(maxHeight: 150)
            }
            TextEditor(text: $draft.text)
                .font(DS.Font.body)
                .focused($focused)
                .frame(minHeight: 90)
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.control).strokeBorder(DS.Palette.hairline))
                .accessibilityLabel("Note text")
                .accessibilityIdentifier("note-editor")
            HStack {
                Text(draft.editingID == nil ? "New note" : "Editing note")
                    .font(DS.Font.secondary).foregroundStyle(DS.Palette.textTertiary)
                Spacer()
                Button("Open Page") { state.noteDraft = nil; state.openSaved(draft.url) }
                Button("Cancel") { state.noteDraft = nil }.keyboardShortcut(.cancelAction)
                Button("Save") { state.noteDraft = draft; state.saveNoteDraft() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && draft.editingID == nil)
                    .accessibilityIdentifier("note-save")
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 460)
        .onAppear { focused = true }
    }
}

/// Names a session before saving it.
struct SessionNameSheet: View {
    @EnvironmentObject private var state: BrowserState
    @State var name: String
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            Text("Save Session").font(DS.Font.title)
            Text("Saves the tabs of \(state.currentSpace?.name ?? "this Space") so you can reopen them together. Your open tabs are not changed.")
                .font(DS.Font.secondary).foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Session name", text: $name)
                .focused($focused)
                .onSubmit(save)
                .accessibilityIdentifier("session-name")
            HStack {
                Spacer()
                Button("Cancel") { state.sessionNameDraft = nil }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 380)
        .onAppear { focused = true }
    }

    private func save() {
        if state.saveSession(named: name) { state.sessionNameDraft = nil }
    }
}

/// A one-line confirmation near the bottom of the page area.
struct NoticeToast: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(Capsule().fill(Color.black.opacity(0.78)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
            .accessibilityIdentifier("notice-toast")
    }
}

/// "Summarise This Page" (⌥⌘S): three points about the page, where they came from, and ways to keep them.
struct SummarySheet: View {
    @EnvironmentObject private var state: BrowserState
    let panel: SummaryPanel

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Spacing.sm) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Summary").font(DS.Font.title)
                Text(panel.title).font(DS.Font.secondary).foregroundStyle(DS.Palette.textSecondary).lineLimit(1)
            }
            Group {
                switch panel.phase {
                case .loading:
                    HStack(spacing: DS.Spacing.xs) {
                        ProgressView().controlSize(.small)
                        Text("Reading the page…").foregroundStyle(DS.Palette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                case .ready(let points):
                    VStack(alignment: .leading, spacing: DS.Spacing.xs) {
                        ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•").foregroundStyle(DS.Palette.textTertiary)
                                Text(point).font(DS.Font.body).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityIdentifier("summary-points")
                case .failed(let message):
                    Text(message).foregroundStyle(DS.Palette.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                }
            }
            Text("\(panel.source) · AI summaries can miss or get things wrong, so check the page before you rely on them.")
                .font(DS.Font.secondary).foregroundStyle(DS.Palette.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if case .ready(let points) = panel.phase {
                    Button("Copy") { copyToPasteboard(points.map { "• \($0)" }.joined(separator: "\n")) }
                    Button("Save as Note") { state.saveSummaryAsNote() }
                }
                Spacer()
                Button("Done") { state.summary = nil }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(DS.Spacing.lg)
        .frame(width: 460)
        .accessibilityIdentifier("summary-sheet")
    }
}
