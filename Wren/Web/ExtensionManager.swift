import AppKit
import WebKit

/// An installed web extension, saved in extensions.json. Its files are copied into
/// Application Support/Wren/Extensions, so the sandboxed app can load them on every launch
/// without keeping access to the folder the user picked.
struct InstalledExtension: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    /// Folder or .zip inside `ExtensionManager.directory`.
    var fileName: String
    var enabled: Bool
    var installedAt: Date
}

/// What Settings shows for an installed extension once WebKit has read it.
struct ExtensionInfo {
    var name: String
    var version: String?
    var summary: String?
    var icon: NSImage?
    var errors: [String]
    var isLoaded: Bool
}

/// One extension's toolbar action for the current tab.
struct ExtensionToolbarItem: Identifiable {
    let id: UUID
    let name: String
    let icon: NSImage?
    let badge: String
    let isEnabled: Bool
}

enum ExtensionInstallError: LocalizedError {
    case noManifest
    case unsupportedFile
    case badCRX
    case noSafariExtension
    case unsupportedSystem

    var errorDescription: String? {
        switch self {
        case .noManifest: return "That folder has no manifest.json. Choose the extension’s unpacked folder (the one that contains manifest.json)."
        case .unsupportedFile: return "Choose an unpacked extension folder, a .zip or .crx file, or an app that contains a Safari extension."
        case .badCRX: return "That .crx file couldn’t be read."
        case .noSafariExtension: return "That app doesn’t contain a Safari web extension."
        case .unsupportedSystem: return "Extensions need macOS 15.4 or later."
        }
    }
}

/// Runs Chrome/Safari-style web extensions (Manifest V2 and V3) through WebKit's
/// WKWebExtension API: content scripts, background pages/service workers, toolbar actions
/// with popups, tabs, storage and messaging. Native messaging isn't available.
@MainActor
final class ExtensionManager: ObservableObject {
    nonisolated static let file = "extensions.json"

    @Published private(set) var installed: [InstalledExtension] = []
    @Published private(set) var info: [UUID: ExtensionInfo] = [:]
    @Published var installError: String?
    @Published private(set) var isInstalling = false
    /// Bumped when an action's badge, icon or title changes, so the toolbar redraws.
    @Published private(set) var actionsVersion = 0

    weak var state: BrowserState?
    /// The toolbar button that action popups hang from.
    weak var anchorView: NSView?

    private var hostStorage: AnyObject?
    private var started = false

    static var isSupported: Bool {
        if #available(macOS 15.4, *) { return true }
        return false
    }

    nonisolated static var directory: URL {
        Persistence.directory.appendingPathComponent("Extensions", isDirectory: true)
    }

    @available(macOS 15.4, *)
    var host: ExtensionHost? { hostStorage as? ExtensionHost }

    func start() {
        guard !started, !UITestSupport.isActive else { return }
        started = true
        installed = Persistence.load([InstalledExtension].self, from: Self.file) ?? []
        guard #available(macOS 15.4, *) else { return }
        hostStorage = ExtensionHost(manager: self)
        for item in installed where item.enabled {
            Task { await load(item) }
        }
    }

    /// Gives a new web view the shared extension controller, so content scripts run in it.
    func configure(_ configuration: WKWebViewConfiguration) {
        if #available(macOS 15.4, *), let host {
            configuration.webExtensionController = host.controller
        }
    }

    private func save() {
        Persistence.save(installed, to: Self.file)
    }

    // MARK: Installing

    func chooseAndInstall() {
        let panel = NSOpenPanel()
        panel.title = "Add Extension"
        panel.message = "Choose an unpacked extension folder (it contains manifest.json), a .zip or .crx file, or an app with a Safari extension."
        panel.prompt = "Add"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await install(from: url) }
    }

    func install(from source: URL) async {
        installError = nil
        guard #available(macOS 15.4, *), let host else {
            installError = ExtensionInstallError.unsupportedSystem.localizedDescription
            return
        }
        isInstalling = true
        defer { isInstalling = false }
        let id = UUID()
        var fileName: String?
        do {
            let name = try Self.importFiles(from: source, id: id)
            fileName = name
            let webExtension = try await WKWebExtension(resourceBaseURL: Self.directory.appendingPathComponent(name))
            guard confirmInstall(webExtension) else {
                try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(name))
                return
            }
            let item = InstalledExtension(id: id,
                                          name: webExtension.displayName ?? source.deletingPathExtension().lastPathComponent,
                                          fileName: name, enabled: true, installedAt: Date())
            installed.append(item)
            save()
            info[id] = try host.load(webExtension, id: id)
        } catch {
            if let fileName, !installed.contains(where: { $0.id == id }) {
                try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(fileName))
            } else if let item = installed.first(where: { $0.id == id }) {
                // Installed but WebKit refused to load it: show why on its Settings row.
                info[id] = ExtensionInfo(name: item.name, version: nil, summary: nil, icon: nil,
                                         errors: [error.localizedDescription], isLoaded: false)
            }
            installError = error.localizedDescription
        }
    }

    /// Like Chrome's "Add extension?" dialog: lists what the extension can read and change.
    @available(macOS 15.4, *)
    private func confirmInstall(_ webExtension: WKWebExtension) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Add “\(webExtension.displayName ?? "this extension")”?"
        var lines: [String] = []
        let patterns = webExtension.allRequestedMatchPatterns.map(\.string).sorted()
        if webExtension.allRequestedMatchPatterns.contains(where: { $0.matchesAllURLs }) {
            lines.append("• Read and change all your data on all websites")
        } else if !patterns.isEmpty {
            lines.append("• Read and change your data on: " + patterns.prefix(6).joined(separator: ", ")
                         + (patterns.count > 6 ? " and \(patterns.count - 6) more" : ""))
        }
        let permissions = webExtension.requestedPermissions.map(\.rawValue).sorted()
        if !permissions.isEmpty {
            lines.append("• Permissions: " + permissions.joined(separator: ", "))
        }
        alert.informativeText = (lines.isEmpty ? "This extension asks for no special permissions." : lines.joined(separator: "\n"))
            + "\n\nOnly add extensions you trust."
        alert.addButton(withTitle: "Add Extension")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private func load(_ item: InstalledExtension) async {
        guard #available(macOS 15.4, *), let host else { return }
        do {
            let webExtension = try await WKWebExtension(resourceBaseURL: Self.directory.appendingPathComponent(item.fileName))
            // Turned off or removed while WebKit was reading it.
            guard installed.contains(where: { $0.id == item.id && $0.enabled }) else { return }
            info[item.id] = try host.load(webExtension, id: item.id)
        } catch {
            info[item.id] = ExtensionInfo(name: item.name, version: nil, summary: nil, icon: nil,
                                          errors: [error.localizedDescription], isLoaded: false)
        }
    }

    func setEnabled(_ enabled: Bool, for item: InstalledExtension) {
        guard let index = installed.firstIndex(where: { $0.id == item.id }) else { return }
        installed[index].enabled = enabled
        save()
        if enabled {
            Task { await load(installed[index]) }
        } else {
            if #available(macOS 15.4, *) { host?.unload(item.id) }
            info[item.id]?.isLoaded = false
        }
    }

    func remove(_ item: InstalledExtension) {
        if #available(macOS 15.4, *) { host?.unload(item.id) }
        installed.removeAll { $0.id == item.id }
        info[item.id] = nil
        try? FileManager.default.removeItem(at: Self.directory.appendingPathComponent(item.fileName))
        save()
    }

    // MARK: Toolbar actions

    func toolbarItems(for tab: BrowserTab?) -> [ExtensionToolbarItem] {
        guard #available(macOS 15.4, *), let host else { return [] }
        return installed.compactMap { item -> ExtensionToolbarItem? in
            guard item.enabled, let context = host.contexts[item.id] else { return nil }
            let action = context.action(for: tab.map(host.adapter(for:)))
            let size = CGSize(width: 16, height: 16)
            let label = action?.label ?? ""
            return ExtensionToolbarItem(id: item.id,
                                        name: label.isEmpty ? (context.webExtension.displayName ?? item.name) : label,
                                        icon: action?.icon(for: size) ?? context.webExtension.icon(for: size),
                                        badge: action?.badgeText ?? "",
                                        isEnabled: action?.isEnabled ?? true)
        }
    }

    /// Clicks the extension's toolbar button: opens its popup or fires `action.onClicked`.
    func performAction(_ id: UUID, tab: BrowserTab?) {
        guard #available(macOS 15.4, *), let host, let context = host.contexts[id] else { return }
        context.performAction(for: tab.map(host.adapter(for:)))
    }

    func actionDidChange() {
        actionsVersion &+= 1
    }

    // MARK: Tab events (keep extensions' view of tabs in sync)

    // Private tabs are never shown to extensions.

    func tabOpened(_ tab: BrowserTab) {
        guard !tab.isPrivate else { return }
        guard #available(macOS 15.4, *), let host, host.isActive else { return }
        host.controller.didOpenTab(host.adapter(for: tab))
    }

    func tabClosed(_ tab: BrowserTab) {
        guard !tab.isPrivate else { return }
        guard #available(macOS 15.4, *), let host else { return }
        if host.isActive {
            host.controller.didCloseTab(host.adapter(for: tab), windowIsClosing: false)
        }
        host.forget(tab)
    }

    func tabActivated(_ tab: BrowserTab, previous: BrowserTab?) {
        guard !tab.isPrivate else { return }
        guard #available(macOS 15.4, *), let host, host.isActive else { return }
        let shownPrevious = previous?.isPrivate == true ? nil : previous
        host.controller.didActivateTab(host.adapter(for: tab), previousActiveTab: shownPrevious.map(host.adapter(for:)))
    }

    func tabChanged(_ tab: BrowserTab) {
        guard !tab.isPrivate else { return }
        guard #available(macOS 15.4, *), let host, host.isActive else { return }
        host.controller.didChangeTabProperties([.URL, .title, .loading], for: host.adapter(for: tab))
    }

    // MARK: Files

    /// Copies an extension into `directory` and returns its file name there.
    /// Accepts an unpacked folder, a .zip, a Chrome .crx, or a Safari extension inside an .app/.appex.
    nonisolated static func importFiles(from source: URL, id: UUID) throws -> String {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: source.path, isDirectory: &isDirectory) else { throw ExtensionInstallError.unsupportedFile }

        switch source.pathExtension.lowercased() {
        case "crx":
            let zip = try zipPayload(ofCRX: Data(contentsOf: source))
            let name = id.uuidString + ".zip"
            try zip.write(to: directory.appendingPathComponent(name), options: .atomic)
            return name
        case "zip":
            let name = id.uuidString + ".zip"
            try fileManager.copyItem(at: source, to: directory.appendingPathComponent(name))
            return name
        case "app", "appex":
            let resources = try safariExtensionResources(in: source)
            try fileManager.copyItem(at: resources, to: directory.appendingPathComponent(id.uuidString))
            return id.uuidString
        default:
            guard isDirectory.boolValue else { throw ExtensionInstallError.unsupportedFile }
            guard fileManager.fileExists(atPath: source.appendingPathComponent("manifest.json").path) else {
                throw ExtensionInstallError.noManifest
            }
            try fileManager.copyItem(at: source, to: directory.appendingPathComponent(id.uuidString))
            return id.uuidString
        }
    }

    /// A .crx is a zip file behind a small header ("Cr24", version, then key/signature sizes).
    nonisolated static func zipPayload(ofCRX data: Data) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 16, Array(bytes[0..<4]) == Array("Cr24".utf8) else { throw ExtensionInstallError.badCRX }
        func uint32(at offset: Int) -> Int {
            Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24
        }
        let start: Int
        switch uint32(at: 4) {
        case 2: start = 16 + uint32(at: 8) + uint32(at: 12)
        case 3: start = 12 + uint32(at: 8)
        default: throw ExtensionInstallError.badCRX
        }
        // Every zip starts with a local file header, "PK\u{3}\u{4}".
        guard start + 4 <= bytes.count, Array(bytes[start..<start + 4]) == [0x50, 0x4B, 0x03, 0x04] else {
            throw ExtensionInstallError.badCRX
        }
        return Data(bytes[start...])
    }

    /// The Resources folder (with manifest.json) of a Safari web extension.
    nonisolated static func safariExtensionResources(in bundle: URL) throws -> URL {
        let fileManager = FileManager.default
        func resources(of appex: URL) -> URL? {
            let folder = appex.appendingPathComponent("Contents/Resources", isDirectory: true)
            return fileManager.fileExists(atPath: folder.appendingPathComponent("manifest.json").path) ? folder : nil
        }
        if bundle.pathExtension.lowercased() == "appex" {
            if let folder = resources(of: bundle) { return folder }
            throw ExtensionInstallError.noSafariExtension
        }
        let plugIns = bundle.appendingPathComponent("Contents/PlugIns", isDirectory: true)
        let items = (try? fileManager.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)) ?? []
        for appex in items where appex.pathExtension.lowercased() == "appex" {
            if let folder = resources(of: appex) { return folder }
        }
        throw ExtensionInstallError.noSafariExtension
    }
}

// MARK: - WebKit glue (macOS 15.4+)

/// Owns the WKWebExtensionController, answers its questions about windows and tabs, and
/// presents action popups.
@available(macOS 15.4, *)
@MainActor
final class ExtensionHost: NSObject, WKWebExtensionControllerDelegate {
    /// Default configuration: extension storage persists across launches.
    let controller = WKWebExtensionController()
    let window = ExtensionWindowAdapter()
    weak var manager: ExtensionManager?
    private(set) var contexts: [UUID: WKWebExtensionContext] = [:]
    private var adapters: [UUID: ExtensionTabAdapter] = [:]
    /// Watches the open action popup so the sidebar hold is released when it closes.
    private var popupCloseObserver: NSObjectProtocol?

    var state: BrowserState? { manager?.state }
    var isActive: Bool { !contexts.isEmpty }

    init(manager: ExtensionManager) {
        self.manager = manager
        super.init()
        window.host = self
        controller.delegate = self
    }

    func load(_ webExtension: WKWebExtension, id: UUID) throws -> ExtensionInfo {
        unload(id)
        let context = WKWebExtensionContext(for: webExtension)
        // A stable identifier keeps the extension's storage between launches.
        context.uniqueIdentifier = id.uuidString
        context.isInspectable = true
        // The user approved these when adding the extension.
        for permission in webExtension.requestedPermissions {
            context.setPermissionStatus(.grantedExplicitly, for: permission)
        }
        for pattern in webExtension.allRequestedMatchPatterns {
            context.setPermissionStatus(.grantedExplicitly, for: pattern)
        }
        let wasActive = isActive
        try controller.load(context)
        contexts[id] = context
        if !wasActive { announceExistingTabs() }
        manager?.actionDidChange()
        return ExtensionInfo(name: webExtension.displayName ?? "Extension",
                             version: webExtension.displayVersion ?? webExtension.version,
                             summary: webExtension.displayDescription,
                             icon: webExtension.icon(for: CGSize(width: 32, height: 32)),
                             errors: webExtension.errors.map { $0.localizedDescription },
                             isLoaded: true)
    }

    func unload(_ id: UUID) {
        guard let context = contexts.removeValue(forKey: id) else { return }
        try? controller.unload(context)
        manager?.actionDidChange()
    }

    func adapter(for tab: BrowserTab) -> ExtensionTabAdapter {
        if let adapter = adapters[tab.id], adapter.tab === tab { return adapter }
        let adapter = ExtensionTabAdapter(tab: tab, host: self)
        adapters[tab.id] = adapter
        return adapter
    }

    func forget(_ tab: BrowserTab) {
        adapters[tab.id] = nil
    }

    /// Tab events aren't sent while no extension is loaded, so the first one learns about
    /// the window and its tabs here.
    private func announceExistingTabs() {
        controller.didOpenWindow(window)
        controller.didFocusWindow(window)
        guard let state else { return }
        for tab in state.allTabs where !tab.isPrivate { controller.didOpenTab(adapter(for: tab)) }
        if let selected = state.selectedTab, !selected.isPrivate {
            controller.didActivateTab(adapter(for: selected), previousActiveTab: nil)
        }
    }

    // MARK: WKWebExtensionControllerDelegate

    func webExtensionController(_ controller: WKWebExtensionController,
                                openWindowsFor extensionContext: WKWebExtensionContext) -> [any WKWebExtensionWindow] {
        [window]
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                focusedWindowFor extensionContext: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        window
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                openNewTabUsing configuration: WKWebExtension.TabConfiguration,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping ((any WKWebExtensionTab)?, (any Error)?) -> Void) {
        guard let state, let tab = state.newTab(url: configuration.url, select: configuration.shouldBeActive) else {
            completionHandler(nil, nil)
            return
        }
        if configuration.shouldBePinned { state.togglePin(tab) }
        completionHandler(adapter(for: tab), nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                presentActionPopup action: WKWebExtension.Action,
                                for context: WKWebExtensionContext,
                                completionHandler: @escaping ((any Error)?) -> Void) {
        guard let popover = action.popupPopover else {
            completionHandler(nil)
            return
        }
        popover.behavior = .transient
        if let anchor = manager?.anchorView, anchor.window != nil {
            popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        } else if let content = NSApp.keyWindow?.contentView {
            // No toolbar button on screen (sidebar hidden): hang it from the top-left corner.
            let rect = NSRect(x: 120, y: content.bounds.maxY - 44, width: 1, height: 1)
            popover.show(relativeTo: rect, of: content, preferredEdge: .minY)
        }
        if popover.isShown { holdSidebar(while: popover) }
        completionHandler(nil)
    }

    /// The popup hangs from the sidebar toolbar. With the sidebar auto-hidden that is a hover
    /// overlay, which would close (and detach the popup) as the pointer moves into the popup, so
    /// the sidebar is held open until the popup closes. WebKit owns the popover's delegate, so this
    /// listens for its close notification instead of replacing the delegate.
    private func holdSidebar(while popover: NSPopover) {
        if let popupCloseObserver { NotificationCenter.default.removeObserver(popupCloseObserver) }
        state?.setSidebarHold(Self.popupHoldKey, true)
        popupCloseObserver = NotificationCenter.default.addObserver(
            forName: NSPopover.didCloseNotification, object: popover, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.releasePopupHold() }
        }
    }

    private func releasePopupHold() {
        if let popupCloseObserver { NotificationCenter.default.removeObserver(popupCloseObserver) }
        popupCloseObserver = nil
        state?.setSidebarHold(Self.popupHoldKey, false)
    }

    static let popupHoldKey = "extension-popup"

    func webExtensionController(_ controller: WKWebExtensionController,
                                didUpdate action: WKWebExtension.Action,
                                forExtensionContext context: WKWebExtensionContext) {
        manager?.actionDidChange()
    }

    /// Optional permissions requested at runtime (`permissions.request`).
    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissions permissions: Set<WKWebExtension.Permission>,
                                in tab: (any WKWebExtensionTab)?,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.Permission>, Date?) -> Void) {
        let names = permissions.map(\.rawValue).sorted().joined(separator: ", ")
        let granted = ask("“\(extensionContext.webExtension.displayName ?? "An extension")” wants more permissions",
                          detail: names)
        completionHandler(granted ? permissions : [], nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissionMatchPatterns matchPatterns: Set<WKWebExtension.MatchPattern>,
                                in tab: (any WKWebExtensionTab)?,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<WKWebExtension.MatchPattern>, Date?) -> Void) {
        let sites = matchPatterns.map(\.string).sorted().joined(separator: ", ")
        let granted = ask("“\(extensionContext.webExtension.displayName ?? "An extension")” wants access to more websites",
                          detail: sites)
        completionHandler(granted ? matchPatterns : [], nil)
    }

    func webExtensionController(_ controller: WKWebExtensionController,
                                promptForPermissionToAccess urls: Set<URL>,
                                in tab: (any WKWebExtensionTab)?,
                                for extensionContext: WKWebExtensionContext,
                                completionHandler: @escaping (Set<URL>, Date?) -> Void) {
        let hosts = Set(urls.compactMap { $0.host() }).sorted().joined(separator: ", ")
        let granted = ask("Allow “\(extensionContext.webExtension.displayName ?? "An extension")” to read and change this site?",
                          detail: hosts)
        completionHandler(granted ? urls : [], nil)
    }

    private func ask(_ message: String, detail: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Don’t Allow")
        return alert.runModal() == .alertFirstButtonReturn
    }
}

/// Wren is a single-window browser; extensions see one window holding every space's tabs.
@available(macOS 15.4, *)
@MainActor
final class ExtensionWindowAdapter: NSObject, WKWebExtensionWindow {
    weak var host: ExtensionHost?

    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] {
        guard let host, let state = host.state else { return [] }
        return state.allTabs.filter { !$0.isPrivate }.map { host.adapter(for: $0) }
    }

    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? {
        guard let host, let tab = host.state?.selectedTab, !tab.isPrivate else { return nil }
        return host.adapter(for: tab)
    }

    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType {
        .normal
    }

    func isPrivate(for context: WKWebExtensionContext) -> Bool {
        false
    }

    func focus(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        NSApp.activate()
        NSApp.mainWindow?.makeKeyAndOrderFront(nil)
        completionHandler(nil)
    }
}

/// Exposes a BrowserTab to extensions (`chrome.tabs` / `browser.tabs`).
@available(macOS 15.4, *)
@MainActor
final class ExtensionTabAdapter: NSObject, WKWebExtensionTab {
    weak var tab: BrowserTab?
    weak var host: ExtensionHost?

    init(tab: BrowserTab, host: ExtensionHost) {
        self.tab = tab
        self.host = host
    }

    private var state: BrowserState? { host?.state }

    func window(for context: WKWebExtensionContext) -> (any WKWebExtensionWindow)? {
        host?.window
    }

    /// nil while the tab sleeps; WebKit treats it as an unloaded tab.
    func webView(for context: WKWebExtensionContext) -> WKWebView? {
        tab?.webView
    }

    func title(for context: WKWebExtensionContext) -> String? {
        tab?.displayTitle
    }

    func url(for context: WKWebExtensionContext) -> URL? {
        tab?.url
    }

    func isPinned(for context: WKWebExtensionContext) -> Bool {
        tab?.isPinned ?? false
    }

    func isSelected(for context: WKWebExtensionContext) -> Bool {
        guard let tab else { return false }
        return state?.selectedTab === tab
    }

    func isLoadingComplete(for context: WKWebExtensionContext) -> Bool {
        !(tab?.isLoading ?? false)
    }

    func zoomFactor(for context: WKWebExtensionContext) -> Double {
        tab?.zoom ?? 1
    }

    func activate(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if let tab { state?.select(tab) }
        completionHandler(nil)
    }

    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if let tab { state?.closeTab(tab) }
        completionHandler(nil)
    }

    func loadURL(_ url: URL, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if let tab { state?.load(url, in: tab) }
        completionHandler(nil)
    }

    func reload(fromOrigin: Bool, for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        if fromOrigin, let webView = tab?.webView {
            webView.reloadFromOrigin()
        } else if let tab {
            state?.reload(tab)
        }
        completionHandler(nil)
    }

    func goBack(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        tab?.webView?.goBack()
        completionHandler(nil)
    }

    func goForward(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        tab?.webView?.goForward()
        completionHandler(nil)
    }
}
