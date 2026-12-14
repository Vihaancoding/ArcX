import Foundation

/// The sheets the window presents. They hang off the window, not the sidebar, so they show
/// even while the sidebar is hidden (or the window is too narrow for it).
enum WindowSheet: String, Identifiable, CaseIterable {
    case iconPicker, note, sessionName, rename, space
    var id: String { rawValue }
}

extension BrowserState {
    /// The sheets that are asked for, in the order they are shown. The icon picker and the
    /// rename sheet are only needed without a docked sidebar (the sidebar edits inline then).
    /// One sheet shows at a time; a request made while another is up waits for it to close.
    func pendingWindowSheets(sidebarDocked: Bool) -> [WindowSheet] {
        var sheets: [WindowSheet] = []
        if iconPickerTabID != nil && !sidebarDocked { sheets.append(.iconPicker) }
        if noteDraft != nil { sheets.append(.note) }
        if sessionNameDraft != nil { sheets.append(.sessionName) }
        if renamingTabID != nil && !sidebarDocked { sheets.append(.rename) }
        if spaceSheet != nil { sheets.append(.space) }
        return sheets
    }

    /// Which sheet to show next: the one already showing while it is still asked for (so a new
    /// request never replaces a half-filled sheet), otherwise the first one asked for.
    static func nextWindowSheet(showing: WindowSheet?, pending: [WindowSheet]) -> WindowSheet? {
        if let showing, pending.contains(showing) { return showing }
        return pending.first
    }

    /// The user closed `sheet` (Esc, Cancel or a click outside): drops its request.
    func dismissWindowSheet(_ sheet: WindowSheet) {
        switch sheet {
        case .iconPicker: hideIconPicker()
        case .note: noteDraft = nil
        case .sessionName: sessionNameDraft = nil
        case .rename: cancelRename()
        case .space: spaceSheet = nil
        }
    }
}
