import Foundation

/// The website permissions ArcX can actually gate. Each case has a real request path:
/// camera/microphone through `WKUIDelegate`, location and notifications through the page shim
/// in `PermissionBridge`. Capabilities WebKit gives an app no hook for (screen sharing,
/// clipboard) are deliberately not cases here, so nothing in the UI pretends to control them.
enum SitePermission: String, Codable, CaseIterable, Identifiable {
    case camera, microphone, location, notifications, screenSharing, clipboard

    var id: String { rawValue }

    var title: String {
        switch self {
        case .camera: return "Camera"
        case .microphone: return "Microphone"
        case .location: return "Location"
        case .notifications: return "Notifications"
        case .screenSharing: return "Screen sharing"
        case .clipboard: return "Clipboard"
        }
    }

    /// Screen sharing is never remembered as "Allow": macOS’s picker asks every time.
    var canBeSavedAsAllow: Bool { self != .screenSharing }

    var symbol: String {
        switch self {
        case .camera: return "camera"
        case .microphone: return "mic"
        case .location: return "location"
        case .notifications: return "bell"
        case .screenSharing: return "rectangle.on.rectangle"
        case .clipboard: return "doc.on.clipboard"
        }
    }

    /// What the prompt says the site wants to do.
    var promptVerb: String {
        switch self {
        case .camera: return "use your camera"
        case .microphone: return "use your microphone"
        case .location: return "know your location"
        case .notifications: return "send you notifications"
        case .screenSharing: return "share your screen"
        case .clipboard: return "read what you copied"
        }
    }
}

enum SiteDecision: String, Codable {
    case allow, deny
}

/// Normalises a web origin to the key decisions are stored under: scheme + host (+ port).
/// `www.` is not stripped — `example.com` and `www.example.com` are different origins.
enum SiteOrigin {
    static func key(scheme: String, host: String, port: Int) -> String {
        let scheme = scheme.lowercased()
        let host = host.lowercased()
        let isDefault = port == 0 || (scheme == "https" && port == 443) || (scheme == "http" && port == 80)
        return isDefault ? "\(scheme)://\(host)" : "\(scheme)://\(host):\(port)"
    }

    static func key(for url: URL?) -> String? {
        guard let url, let scheme = url.scheme, scheme == "http" || scheme == "https",
              let host = url.host(), !host.isEmpty else { return nil }
        return key(scheme: scheme, host: host, port: url.port ?? 0)
    }
}

struct SitePermissionData: Codable, Equatable {
    /// profile id → origin → permission → decision. Keyed by profile first, so one profile's
    /// decisions are never consulted for (or shown to) another.
    var decisions: [String: [String: [String: SiteDecision]]] = [:]
}

/// ArcX's own per-site preferences (not macOS's privacy decisions — those live in System
/// Settings and are read, never written, by ArcX). Only explicit "remember" choices are stored.
@MainActor
final class SitePermissionStore: ObservableObject {
    nonisolated static let file = "sitepermissions.json"

    @Published private(set) var data: SitePermissionData
    private let persists: Bool

    init(persists: Bool = true) {
        self.persists = persists
        data = persists ? (Persistence.load(SitePermissionData.self, from: Self.file) ?? SitePermissionData()) : SitePermissionData()
    }

    /// "Allow" answered without "Remember": valid until ArcX quits, never written to disk.
    private var sessionAllowed: Set<String> = []

    private func sessionKey(_ permission: SitePermission, _ origin: String, _ profile: UUID) -> String {
        "\(profile.uuidString)|\(origin)|\(permission.rawValue)"
    }

    func decision(_ permission: SitePermission, origin: String, profile: UUID) -> SiteDecision? {
        if let saved = data.decisions[profile.uuidString]?[origin]?[permission.rawValue] { return saved }
        return sessionAllowed.contains(sessionKey(permission, origin, profile)) ? .allow : nil
    }

    func allowForSession(_ permission: SitePermission, origin: String, profile: UUID) {
        sessionAllowed.insert(sessionKey(permission, origin, profile))
    }

    /// The decision that was saved on disk, ignoring session-only allows (what the controls show).
    func savedDecision(_ permission: SitePermission, origin: String, profile: UUID) -> SiteDecision? {
        data.decisions[profile.uuidString]?[origin]?[permission.rawValue]
    }

    /// `nil` clears the decision (back to "ask").
    func set(_ decision: SiteDecision?, for permission: SitePermission, origin: String, profile: UUID) {
        let key = profile.uuidString
        sessionAllowed.remove(sessionKey(permission, origin, profile))
        if let decision {
            data.decisions[key, default: [:]][origin, default: [:]][permission.rawValue] = decision
        } else {
            data.decisions[key]?[origin]?[permission.rawValue] = nil
            if data.decisions[key]?[origin]?.isEmpty == true { data.decisions[key]?[origin] = nil }
            if data.decisions[key]?.isEmpty == true { data.decisions[key] = nil }
        }
        save()
    }

    func resetSite(origin: String, profile: UUID) {
        sessionAllowed = sessionAllowed.filter { !$0.hasPrefix("\(profile.uuidString)|\(origin)|") }
        data.decisions[profile.uuidString]?[origin] = nil
        save()
    }

    /// Called when a profile is deleted, so its decisions don't linger.
    func forgetProfile(_ profile: UUID) {
        sessionAllowed = sessionAllowed.filter { !$0.hasPrefix(profile.uuidString) }
        data.decisions[profile.uuidString] = nil
        save()
    }

    private func save() {
        guard persists else { return }
        Persistence.save(data, to: Self.file)
    }
}
