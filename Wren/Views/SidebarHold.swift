import SwiftUI

/// Keeps the hover-revealed sidebar open while `active` is true. Put it on the view that owns a
/// sheet, popover or alert, so the overlay is not removed (taking that sheet with it) when the
/// pointer moves into the sheet. The hold is released when the view goes away, so it cannot stick.
private struct SidebarHold: ViewModifier {
    @EnvironmentObject private var state: BrowserState
    let key: String
    let active: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: active, initial: true) { _, isActive in
                state.setSidebarHold(key, isActive)
            }
            .onDisappear { state.setSidebarHold(key, false) }
    }
}

extension View {
    func holdsSidebarOpen(_ key: String, while active: Bool) -> some View {
        modifier(SidebarHold(key: key, active: active))
    }
}
