import Foundation
import WebKit

extension BrowserState {
    /// Saves new proxy settings and applies them to every profile and to private tabs.
    func updateProxy(_ settings: ProxySettings, password: String? = nil) {
        if let password { ProxySettings.storePassword(password) }
        var settings = settings
        if !settings.isUsable { settings.enabled = false }
        settings.save(to: BrowserState.preferences)
        proxySettings = settings
        applyProxy()
    }

    /// The toolbar button and the command bar. Does nothing until an address has been entered.
    func toggleProxy() {
        guard proxySettings.isUsable else {
            showNotice("Add a proxy address in Settings › Proxy first")
            return
        }
        var settings = proxySettings
        settings.enabled.toggle()
        updateProxy(settings)
        showNotice(settings.enabled ? "Proxy on: \(settings.summary)" : "Proxy off")
    }

    /// Applies the saved settings to the data stores that exist now. Stores made later pick them
    /// up when they are created. Pages already loaded keep their connections until reloaded.
    func applyProxy() {
        let configurations = proxySettings.configurations()
        for profile in profiles { profile.dataStore.proxyConfigurations = configurations }
        existingPrivateStore?.proxyConfigurations = configurations
    }
}
