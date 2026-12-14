import Foundation

extension BrowserState {
    /// True while a sheet, popover or alert that belongs to the sidebar is open. The auto-hiding
    /// sidebar is a hover overlay: when the pointer moves into such a window the overlay sees it
    /// as leaving, so it must not close while one is showing.
    var sidebarHeldOpen: Bool { !sidebarHolds.isEmpty }

    /// Records that the thing named `key` is open (`on`) or has closed.
    func setSidebarHold(_ key: String, _ on: Bool) {
        if on {
            if !sidebarHolds.contains(key) { sidebarHolds.insert(key) }
        } else if sidebarHolds.contains(key) {
            sidebarHolds.remove(key)
        }
    }
}
