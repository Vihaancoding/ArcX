import Foundation
import Security

enum KeychainError: LocalizedError {
    case status(OSStatus)

    var errorDescription: String? {
        switch self {
        case .status(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "OSStatus \(status)"
            return message
        }
    }
}

/// Keychain access. Decrypted passwords are only ever written here.
enum KeychainStore {
    static let importedDescription = "ArcX imported password"
    /// Passwords the user saved while signing in on a page.
    static let savedDescription = "ArcX saved password"
    /// Only items ArcX wrote itself are listed or filled; other apps' items are never read.
    static let ownDescriptions = [savedDescription, importedDescription]

    struct Item: Identifiable, Hashable {
        let server: String
        let account: String
        var id: String { server + "\u{1F}" + account }
    }

    /// Reads a generic password item owned by another app (e.g. "Arc Safe Storage").
    /// macOS shows its own prompt asking the user to allow access.
    static func readGenericPassword(service: String) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError.status(status)
        }
        return data
    }

    /// A generic password ArcX owns itself (for example the Summaries API key), by service and account.
    static func genericPassword(service: String, account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    static func saveGenericPassword(service: String, account: String, data: Data) throws {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        var attributes = base
        attributes[kSecValueData as String] = data
        attributes[kSecAttrLabel as String] = "ArcX Summaries"
        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update: [String: Any] = [kSecValueData as String: data]
            let updateStatus = SecItemUpdate(base as CFDictionary, update as CFDictionary)
            guard updateStatus == errSecSuccess else { throw KeychainError.status(updateStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.status(status)
        }
    }

    static func deleteGenericPassword(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static func savePassword(server: String, account: String, password: Data, secure: Bool,
                             description: String = importedDescription) throws {
        let protocolValue = secure ? kSecAttrProtocolHTTPS : kSecAttrProtocolHTTP
        let base: [String: Any] = [
            kSecClass as String: kSecClassInternetPassword,
            kSecAttrServer as String: server,
            kSecAttrAccount as String: account,
            kSecAttrProtocol as String: protocolValue
        ]
        var attributes = base
        attributes[kSecValueData as String] = password
        attributes[kSecAttrDescription as String] = description
        attributes[kSecAttrLabel as String] = server
        attributes[kSecAttrComment as String] = description == importedDescription ? "Imported into ArcX" : "Saved by ArcX"

        let status = SecItemAdd(attributes as CFDictionary, nil)
        if status == errSecDuplicateItem {
            let update: [String: Any] = [
                kSecValueData as String: password,
                kSecAttrDescription as String: description
            ]
            let updateStatus = SecItemUpdate(base as CFDictionary, update as CFDictionary)
            guard updateStatus == errSecSuccess else { throw KeychainError.status(updateStatus) }
        } else if status != errSecSuccess {
            throw KeychainError.status(status)
        }
    }

    /// Every password ArcX imported or saved.
    static func listAll() -> [Item] {
        let items = ownDescriptions.flatMap { description in
            find([kSecAttrDescription as String: description])
        }
        return Array(Set(items)).sorted { ($0.server, $0.account) < ($1.server, $1.account) }
    }

    /// Saved accounts for a site. `secure == false` (an http page) never sees https passwords.
    static func accounts(forHost host: String, secure: Bool) -> [Item] {
        let items = serverVariants(host).flatMap { server in
            ownDescriptions.flatMap { description in
                find([kSecAttrServer as String: server, kSecAttrDescription as String: description], secure: secure)
            }
        }
        var seen = Set<String>()
        return items.filter { seen.insert($0.account).inserted }
            .sorted { $0.account.localizedCaseInsensitiveCompare($1.account) == .orderedAscending }
    }

    /// The password for one account of a site, looked up the same way as `accounts(forHost:secure:)`.
    static func password(forHost host: String, account: String, secure: Bool) -> String? {
        guard let item = accounts(forHost: host, secure: secure).first(where: { $0.account == account }) else { return nil }
        return password(server: item.server, account: account, protocolValue: secure ? nil : kSecAttrProtocolHTTP)
    }

    static func password(server: String, account: String, protocolValue: CFString? = nil) -> String? {
        for description in ownDescriptions {
            var query: [String: Any] = [
                kSecClass as String: kSecClassInternetPassword,
                kSecAttrServer as String: server,
                kSecAttrAccount as String: account,
                kSecAttrDescription as String: description,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            if let protocolValue { query[kSecAttrProtocol as String] = protocolValue }
            var result: AnyObject?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
               let data = result as? Data, let password = String(data: data, encoding: .utf8) {
                return password
            }
        }
        return nil
    }

    static func delete(_ item: Item) {
        for description in ownDescriptions {
            let query: [String: Any] = [
                kSecClass as String: kSecClassInternetPassword,
                kSecAttrServer as String: item.server,
                kSecAttrAccount as String: item.account,
                kSecAttrDescription as String: description
            ]
            SecItemDelete(query as CFDictionary)
        }
    }

    static func deleteAll() {
        for description in ownDescriptions {
            let query: [String: Any] = [
                kSecClass as String: kSecClassInternetPassword,
                kSecAttrDescription as String: description
            ]
            SecItemDelete(query as CFDictionary)
        }
    }

    /// "www.example.com" and "example.com" share passwords.
    static func serverVariants(_ host: String) -> [String] {
        let lower = host.lowercased()
        if lower.hasPrefix("www.") { return [lower, String(lower.dropFirst(4))] }
        return [lower, "www." + lower]
    }

    private static func find(_ attributes: [String: Any], secure: Bool? = nil) -> [Item] {
        var query = attributes
        query[kSecClass as String] = kSecClassInternetPassword
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let rows = result as? [[String: Any]] else { return [] }
        return rows.compactMap { row -> Item? in
            guard let server = row[kSecAttrServer as String] as? String else { return nil }
            if secure == false, (row[kSecAttrProtocol as String] as? String) == (kSecAttrProtocolHTTPS as String) {
                return nil
            }
            return Item(server: server, account: row[kSecAttrAccount as String] as? String ?? "")
        }
    }
}
