import SwiftUI

/// The parts of the History window. Held in `BrowserState` so "Show Archive" can open the
/// window straight onto the archive, even when the window is already open.
enum HistorySection: Int, CaseIterable, Identifiable {
    case history, bookmarks, archived

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .history: return "History"
        case .bookmarks: return "Bookmarks"
        case .archived: return "Archived"
        }
    }
}

struct HistoryView: View {
    @EnvironmentObject private var state: BrowserState
    @State private var query = ""
    @State private var confirmClear = false
    @State private var selectedHistory = Set<UUID>()

    private static let maxRows = 600

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $state.historySection) {
                    ForEach(HistorySection.allCases) { section in
                        Text(section.title).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 300)
                Spacer()
                TextField("Search", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
            }
            .padding(12)

            Divider()

            switch state.historySection {
            case .history: historyList
            case .bookmarks: bookmarkList
            case .archived: archivedList
            }

            Divider()
            HStack {
                Text(footerText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                switch state.historySection {
                case .history:
                    if !selectedHistory.isEmpty {
                        Button("Delete \(selectedHistory.count) Selected", role: .destructive) {
                            deleteHistory(selectedHistory)
                        }
                    }
                    Button("Clear History…") { confirmClear = true }
                        .disabled(state.history.isEmpty)
                case .archived:
                    Button("Clear Archive") { state.clearArchive() }
                        .disabled(state.archivedTabs.isEmpty)
                case .bookmarks:
                    EmptyView()
                }
            }
            .padding(10)
        }
        .frame(minWidth: 560, minHeight: 360)
        .confirmationDialog("Clear the browsing history of the “\(state.currentProfile?.name ?? "")” profile?", isPresented: $confirmClear) {
            Button("Clear History", role: .destructive) { state.clearHistory() }
        }
    }

    private var footerText: String {
        switch state.historySection {
        case .history: return "\(state.history.count) entries in the “\(state.currentProfile?.name ?? "")” profile"
        case .bookmarks: return "\(state.bookmarks.count) bookmarks"
        case .archived: return "\(state.archivedTabs.count) archived tabs · unused Today tabs move here instead of closing"
        }
    }

    private var filteredArchive: [ArchivedTab] {
        let needle = query.lowercased()
        let all = Array(state.archivedTabs.reversed())
        guard !needle.isEmpty else { return all }
        return all.filter {
            $0.title.lowercased().contains(needle) || $0.url.absoluteString.lowercased().contains(needle)
                || $0.spaceName.lowercased().contains(needle)
        }
    }

    private var archivedList: some View {
        List(filteredArchive) { item in
            HStack(spacing: 10) {
                TabIconView(customIcon: item.customIcon, customIconColor: item.customIconColor,
                            faviconURL: item.faviconURL, pageURL: item.url, size: 16, fallbackText: item.title)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).lineLimit(1)
                    Text("\(item.spaceName) · \(item.url.host() ?? item.url.absoluteString)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(item.archivedAt, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button("Restore") { state.restoreArchived(item) }
                    .buttonStyle(.borderless)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { state.restoreArchived(item) }
        }
        .overlay {
            if filteredArchive.isEmpty {
                if query.isEmpty {
                    EmptyStateView(symbol: "archivebox", title: "Nothing archived yet",
                                   message: "Today tabs you haven’t used for a while move here instead of disappearing. Pinned tabs are never archived.")
                } else {
                    EmptyStateView(symbol: "magnifyingglass", title: "No matches")
                }
            }
        }
    }

    private var filteredHistory: [HistoryEntry] {
        let needle = query.lowercased()
        var result: [HistoryEntry] = []
        for entry in state.history.reversed() {
            if result.count >= Self.maxRows { break }
            if needle.isEmpty || entry.title.lowercased().contains(needle) || entry.url.absoluteString.lowercased().contains(needle) {
                result.append(entry)
            }
        }
        return result
    }

    private var filteredBookmarks: [Bookmark] {
        let needle = query.lowercased()
        guard !needle.isEmpty else { return state.bookmarks }
        return state.bookmarks.filter {
            $0.title.lowercased().contains(needle) || $0.url.absoluteString.lowercased().contains(needle)
                || ($0.folder?.lowercased().contains(needle) ?? false)
        }
    }

    private func entries(for ids: Set<UUID>) -> [HistoryEntry] {
        filteredHistory.filter { ids.contains($0.id) }
    }

    private func deleteHistory(_ ids: Set<UUID>) {
        state.removeHistory(ids: ids)
        selectedHistory.subtract(ids)
    }

    private var historyList: some View {
        List(filteredHistory, selection: $selectedHistory) { entry in
            HStack(spacing: 10) {
                Image(systemName: "clock")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title.isEmpty ? entry.url.absoluteString : entry.title)
                        .lineLimit(1)
                    Text(entry.url.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .contextMenu(forSelectionType: UUID.self) { ids in
            let picked = entries(for: ids)
            if !picked.isEmpty {
                Button(picked.count == 1 ? "Open in New Tab" : "Open \(picked.count) in New Tabs") {
                    for entry in picked { state.newTab(url: entry.url) }
                }
                if picked.count == 1, let entry = picked.first {
                    Button("Copy Link") { copyToPasteboard(entry.url.absoluteString) }
                }
                Divider()
                Button(picked.count == 1 ? "Delete from History" : "Delete \(picked.count) from History",
                       role: .destructive) { deleteHistory(ids) }
            }
        } primaryAction: { ids in
            for entry in entries(for: ids) { state.newTab(url: entry.url) }
        }
        .onDeleteCommand { deleteHistory(selectedHistory) }
        .overlay {
            if filteredHistory.isEmpty {
                if query.isEmpty {
                    EmptyStateView(symbol: "clock", title: "No history yet",
                                   message: "Pages you visit in this profile appear here.")
                } else {
                    EmptyStateView(symbol: "magnifyingglass", title: "No matches")
                }
            }
        }
    }

    private var bookmarkList: some View {
        List(filteredBookmarks) { bookmark in
            HStack(spacing: 10) {
                Image(systemName: "bookmark")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(bookmark.title)
                        .lineLimit(1)
                    Text(bookmark.folder.map { "\($0) — \(bookmark.url.absoluteString)" } ?? bookmark.url.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { state.newTab(url: bookmark.url) }
            .contextMenu {
                Button("Open in New Tab") { state.newTab(url: bookmark.url) }
                Button("Copy Link") { copyToPasteboard(bookmark.url.absoluteString) }
                Divider()
                Button("Delete Bookmark", role: .destructive) { state.removeBookmark(bookmark) }
            }
        }
        .overlay {
            if filteredBookmarks.isEmpty {
                if query.isEmpty {
                    EmptyStateView(symbol: "bookmark", title: "No bookmarks",
                                   message: "Import them from Arc with File › Import from Arc…")
                } else {
                    EmptyStateView(symbol: "magnifyingglass", title: "No matches")
                }
            }
        }
    }
}
