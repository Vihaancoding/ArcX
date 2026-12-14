import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// What a drop onto the sidebar resolved to.
enum SidebarDropItem {
    case tab(BrowserTab)
    case favorite(Bookmark)
    /// A link or URL text dragged in from a page or another app; it opens as a new tab.
    case url(URL)
}

/// AppKit-backed sidebar drag and drop (`onDrag` / `onDrop` with `NSItemProvider`).
///
/// Drags started in the sidebar are recorded in `BrowserState` (`draggingTabID` /
/// `draggingFavoriteID`) so drops resolve them immediately. The provider also carries a
/// plain-text payload — "wren-tab:<uuid>" or "wren-favorite:<uuid>" — as a fallback, and
/// anything else that is a URL (or URL text) opens as a new tab.
enum TabDrag {
    static let prefix = "wren-tab:"
    static let favoritePrefix = "wren-favorite:"
    static let dropTypes: [UTType] = [.plainText, .utf8PlainText, .text, .url]

    static func payload(for tab: BrowserTab) -> String { prefix + tab.id.uuidString }
    static func payload(for favorite: Bookmark) -> String { favoritePrefix + favorite.id.uuidString }

    static func tabID(from string: String) -> UUID? { uuid(in: string, after: prefix) }
    static func favoriteID(from string: String) -> UUID? { uuid(in: string, after: favoritePrefix) }

    private static func uuid(in string: String, after prefix: String) -> UUID? {
        guard string.hasPrefix(prefix) else { return nil }
        return UUID(uuidString: String(string.dropFirst(prefix.count)))
    }

    // MARK: Dragging

    @MainActor
    static func itemProvider(for tab: BrowserTab, state: BrowserState) -> NSItemProvider {
        state.beginDrag(tab: tab)
        state.logDropEvent("begin \(tab.displayTitle)")
        let provider = NSItemProvider(object: payload(for: tab) as NSString)
        provider.suggestedName = tab.displayTitle
        return provider
    }

    @MainActor
    static func itemProvider(for favorite: Bookmark, state: BrowserState) -> NSItemProvider {
        state.beginDrag(favorite: favorite)
        let provider = NSItemProvider(object: payload(for: favorite) as NSString)
        provider.suggestedName = favorite.title
        return provider
    }

    // MARK: Dropping

    /// Resolves a drop and calls `perform` on the main actor. Sidebar drags resolve from the
    /// recorded drag state right away; everything else loads from the item provider.
    @MainActor
    static func resolve(_ providers: [NSItemProvider], state: BrowserState,
                        perform: @escaping @MainActor (SidebarDropItem) -> Void) -> Bool {
        if let tab = state.draggedTab {
            state.endDrag()
            perform(.tab(tab))
            return true
        }
        if let favorite = state.draggedFavorite {
            state.endDrag()
            perform(.favorite(favorite))
            return true
        }
        state.endDrag()

        if let provider = providers.first(where: { $0.canLoadObject(ofClass: NSURL.self) }) {
            _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                guard let url = (object as? NSURL)?.absoluteURL else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let item = item(from: url.absoluteString, state: state) { perform(item) }
                    }
                }
            }
            return true
        }
        if let provider = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) {
            _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                guard let string = object as? String else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let item = item(from: string, state: state) { perform(item) }
                    }
                }
            }
            return true
        }
        return false
    }

    @MainActor
    private static func item(from string: String, state: BrowserState) -> SidebarDropItem? {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if let id = tabID(from: trimmed) { return state.tab(withID: id).map { .tab($0) } }
        if let id = favoriteID(from: trimmed) { return state.favorite(withID: id).map { .favorite($0) } }
        return URLParser.url(from: trimmed).map { .url($0) }
    }

    /// Puts the dropped item into `space`'s pinned/Today section before `anchor` (nil = end).
    /// Dropping before a tab inside a pinned folder files it into that folder.
    @MainActor
    static func place(_ item: SidebarDropItem, state: BrowserState, space: Space, pinned: Bool, before anchor: BrowserTab?) {
        let tab: BrowserTab
        switch item {
        case .tab(let dragged):
            tab = dragged
        case .favorite(let favorite):
            guard let opened = state.newTab(url: favorite.url, in: space, select: false) else { return }
            opened.customIcon = favorite.customIcon
            opened.customIconColor = favorite.customIconColor
            tab = opened
        case .url(let url):
            guard let opened = state.newTab(url: url, in: space, select: false) else { return }
            tab = opened
        }
        withAnimation(DS.Motion.standard) {
            state.moveTab(tab, to: space, pinned: pinned, before: anchor)
        }
    }

    /// Adds the dropped item to `space`'s Favorites before `anchor` (nil = end). Tabs stay open.
    @MainActor
    static func addToFavorites(_ item: SidebarDropItem, state: BrowserState, space: Space, before anchor: Bookmark?) {
        let index = anchor.flatMap { a in space.favorites.firstIndex { $0.id == a.id } }
        withAnimation(DS.Motion.standard) {
            switch item {
            case .tab(let tab):
                state.addToFavorites(tab, at: index, in: space)
            case .favorite(let favorite):
                state.moveFavorite(favorite, before: anchor, in: space)
            case .url(let url):
                state.addFavorite(Bookmark(title: url.host() ?? url.absoluteString, url: url), at: index, in: space)
            }
        }
    }
}

extension View {
    /// Accepts sidebar tabs, favorites, links and URL text.
    /// `name` only labels the target in the UI-test drop log. `rejectsPrivateTabs` makes the
    /// target ignore (and not highlight for) a private tab, as Favorites must: they are saved.
    func sidebarDrop(_ name: String, isTargeted: Binding<Bool>?, rejectsPrivateTabs: Bool = false,
                     perform: @escaping @MainActor (SidebarDropItem) -> Void) -> some View {
        modifier(SidebarDropModifier(name: name, isTargeted: isTargeted, rejectsPrivateTabs: rejectsPrivateTabs,
                                     perform: perform))
    }
}

private struct SidebarDropModifier: ViewModifier {
    @EnvironmentObject private var state: BrowserState
    let name: String
    let isTargeted: Binding<Bool>?
    let rejectsPrivateTabs: Bool
    let perform: @MainActor (SidebarDropItem) -> Void

    func body(content: Content) -> some View {
        content.onDrop(of: TabDrag.dropTypes,
                       delegate: SidebarDropDelegate(name: name, state: state, isTargeted: isTargeted,
                                                     rejectsPrivateTabs: rejectsPrivateTabs, perform: perform))
    }
}

/// Proposes a *move* for drags that started in the sidebar, so the pointer shows no green
/// "+" copy badge; links and text dragged in from elsewhere are still copies.
@MainActor
private struct SidebarDropDelegate: DropDelegate {
    let name: String
    let state: BrowserState
    let isTargeted: Binding<Bool>?
    let rejectsPrivateTabs: Bool
    let perform: @MainActor (SidebarDropItem) -> Void

    /// A private tab dragged over a target that must not take one.
    private var refused: Bool { rejectsPrivateTabs && state.draggingPrivateTab }

    func validateDrop(info: DropInfo) -> Bool {
        let valid = !refused && info.hasItemsConforming(to: TabDrag.dropTypes)
        state.logDropEvent("\(name) validate \(valid)")
        return valid
    }

    func dropEntered(info: DropInfo) {
        state.logDropEvent("\(name) entered")
        guard !refused else { return }
        isTargeted?.wrappedValue = true
    }

    func dropExited(info: DropInfo) {
        state.logDropEvent("\(name) exited")
        isTargeted?.wrappedValue = false
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        if refused { return DropProposal(operation: .forbidden) }
        let internalDrag = state.draggingTabID != nil || state.draggingFavoriteID != nil
        state.logDropEvent("\(name) updated \(internalDrag ? "move" : "copy")")
        return DropProposal(operation: internalDrag ? .move : .copy)
    }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted?.wrappedValue = false
        guard !refused else {
            state.endDrag()
            return false
        }
        let accepted = TabDrag.resolve(info.itemProviders(for: TabDrag.dropTypes), state: state, perform: perform)
        state.logDropEvent("\(name) perform \(accepted)")
        return accepted
    }
}

/// Floating preview shown under the pointer while dragging a tab or favorite.
struct DragPreview: View {
    let title: String
    let faviconURL: URL?
    let pageURL: URL?
    var customIcon: String?
    var customIconColor: String?

    var body: some View {
        HStack(spacing: 8) {
            TabIconView(customIcon: customIcon, customIconColor: customIconColor,
                        faviconURL: faviconURL, pageURL: pageURL, size: 16)
            Text(title).font(DS.Font.row).lineLimit(1)
        }
        .padding(.horizontal, 12)
        .frame(width: 220, height: 32, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: DS.Radius.item, style: .continuous))
    }
}
