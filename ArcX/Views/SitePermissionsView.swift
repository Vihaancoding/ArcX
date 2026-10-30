import SwiftUI

/// The current site's permissions and their states. ArcX's saved choice and macOS's own setting
/// are shown separately: a site can be "Allowed" here and still be off in System Settings.
struct SitePermissionsView: View {
    @EnvironmentObject private var state: BrowserState
    @ObservedObject var tab: BrowserTab

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let site = state.siteOrigin(of: tab) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Permissions for")
                        .font(DS.Font.secondary)
                        .foregroundStyle(DS.Palette.textSecondary)
                    Text(host(site.key)).font(.headline).lineLimit(1).truncationMode(.middle)
                }
                ForEach(SitePermission.allCases) { permission in
                    PermissionRow(permission: permission, tab: tab, store: state.sitePermissions, site: site, systemRefresh: refreshToken)
                }
                Divider()
                HStack {
                    Button("Reset This Site") { state.resetSitePermissions(for: tab) }
                    Spacer()
                }
                Text("Choices here are ArcX’s saved preferences for this site and profile. macOS decides separately in System Settings › Privacy & Security.")
                    .font(DS.Font.secondary)
                    .foregroundStyle(DS.Palette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Permissions are available on websites (http and https pages).")
                    .foregroundStyle(DS.Palette.textSecondary)
            }
        }
        .padding(14)
        .frame(width: 330)
        .task { await SystemAccess.refreshNotifications(); refreshToken += 1 }
        .accessibilityIdentifier("site-permissions")
    }

    @State private var refreshToken = 0

    private func host(_ key: String) -> String {
        URL(string: key)?.host() ?? key
    }
}

private struct PermissionRow: View {
    @EnvironmentObject private var state: BrowserState
    let permission: SitePermission
    @ObservedObject var tab: BrowserTab
    @ObservedObject var store: SitePermissionStore
    let site: (key: String, profile: UUID)
    /// Changes when the asynchronous notification status arrives, so the row re-reads it.
    let systemRefresh: Int

    private var decision: SiteDecision? {
        store.savedDecision(permission, origin: site.key, profile: site.profile)
    }

    var body: some View {
        let system = SystemAccess.status(permission)
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Label(permission.title, systemImage: permission.symbol)
                Spacer()
                Picker(permission.title, selection: Binding(
                    get: { decision },
                    set: { state.setSitePermission($0, permission, for: tab) }
                )) {
                    Text("Ask").tag(SiteDecision?.none)
                    if permission.canBeSavedAsAllow { Text("Allow").tag(SiteDecision?.some(.allow)) }
                    Text("Block").tag(SiteDecision?.some(.deny))
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .accessibilityIdentifier("permission-\(permission.rawValue)")
            }
            Text(stateText)
                .font(DS.Font.secondary)
                .foregroundStyle(DS.Palette.textSecondary)
            if system == .denied || system == .restricted, decision != .deny {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(system == .restricted
                         ? "Restricted on this Mac. Sites can’t use it."
                         : "Off for ArcX in System Settings. Sites can’t use it until you turn it on.")
                        .font(DS.Font.secondary)
                    if system == .denied {
                        Button("Open Settings") { SystemAccess.openSettings(for: permission) }
                            .buttonStyle(.link)
                            .font(DS.Font.secondary)
                    }
                }
            }
        }
    }

    private var stateText: String {
        switch decision {
        case .allow: return "Allowed on this site"
        case .deny: return "Blocked on this site"
        case nil:
            switch permission {
            case .screenSharing: return "Not yet requested. macOS asks what to share every time."
            case .clipboard: return "Not yet requested. Reading what you copied needs your OK; copying from a page doesn’t."
            default: return "Not yet requested. ArcX will ask when the site needs it."
            }
        }
    }
}
