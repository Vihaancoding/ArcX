import Foundation
import CryptoKit
import Security

/// A passkey ArcX created. The private key never leaves this Mac: it lives in the Secure Enclave
/// when there is one (the Keychain then only holds an encrypted handle that works on this Mac
/// alone), otherwise in the login Keychain.
struct Passkey: Identifiable, Hashable {
    /// Credential ID, base64url.
    let id: String
    let rpID: String
    /// The site's user handle (`user.id`), base64url.
    let userHandle: String
    let userName: String
    let displayName: String
    let created: Date
    let secureEnclave: Bool
}

/// Keychain storage, key creation and signing for ArcX's own passkeys.
enum PasskeyStore {
    static let service = "ArcX passkey"

    /// Non-secret metadata, kept in the item's generic attribute so listing needs no key data.
    private struct Metadata: Codable {
        let rpID: String
        let userHandle: String
        let userName: String
        let displayName: String
        let created: Date
        let secureEnclave: Bool
    }

    // MARK: Listing

    static func all() -> [Passkey] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let rows = result as? [[String: Any]] else { return [] }
        return rows.compactMap { row -> Passkey? in
            guard let id = row[kSecAttrAccount as String] as? String,
                  let blob = row[kSecAttrGeneric as String] as? Data,
                  let meta = try? JSONDecoder().decode(Metadata.self, from: blob) else { return nil }
            return Passkey(id: id, rpID: meta.rpID, userHandle: meta.userHandle, userName: meta.userName,
                           displayName: meta.displayName, created: meta.created, secureEnclave: meta.secureEnclave)
        }
        .sorted { ($0.rpID, $0.userName) < ($1.rpID, $1.userName) }
    }

    static func passkeys(forRP rpID: String) -> [Passkey] {
        all().filter { $0.rpID == rpID }
    }

    // MARK: Creating

    struct Created {
        let passkey: Passkey
        let publicKey: P256.Signing.PublicKey
        let credentialID: Data
    }

    /// Makes a new key pair and saves it. A passkey for the same site and user replaces the old one.
    static func create(rpID: String, userHandle: Data, userName: String, displayName: String) throws -> Created {
        let credentialID = Data((0..<32).map { _ in UInt8.random(in: .min ... .max) })
        let keyData: Data
        let publicKey: P256.Signing.PublicKey
        var secureEnclave = false
        if SecureEnclave.isAvailable, let key = try? SecureEnclave.P256.Signing.PrivateKey() {
            keyData = key.dataRepresentation
            publicKey = key.publicKey
            secureEnclave = true
        } else {
            let key = P256.Signing.PrivateKey()
            keyData = key.rawRepresentation
            publicKey = key.publicKey
        }

        let handle = userHandle.base64URLEncodedString()
        for old in passkeys(forRP: rpID) where old.userHandle == handle {
            delete(old)
        }

        let meta = Metadata(rpID: rpID, userHandle: handle, userName: userName, displayName: displayName,
                            created: Date(), secureEnclave: secureEnclave)
        let id = credentialID.base64URLEncodedString()
        let metadata = try JSONEncoder().encode(meta)
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id,
            kSecAttrLabel as String: "Passkey for \(rpID)",
            kSecAttrDescription as String: "ArcX passkey",
            kSecAttrGeneric as String: metadata,
            kSecValueData as String: keyData
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw KeychainError.status(status) }
        let passkey = Passkey(id: id, rpID: rpID, userHandle: handle, userName: userName, displayName: displayName,
                              created: meta.created, secureEnclave: secureEnclave)
        return Created(passkey: passkey, publicKey: publicKey, credentialID: credentialID)
    }

    // MARK: Signing

    /// ECDSA P-256 / SHA-256 signature in DER form, as WebAuthn's ES256 expects.
    static func sign(_ data: Data, with passkey: Passkey) throws -> Data {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: passkey.id,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let keyData = result as? Data else { throw KeychainError.status(status) }
        if passkey.secureEnclave {
            let key = try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: keyData)
            return try key.signature(for: data).derRepresentation
        }
        let key = try P256.Signing.PrivateKey(rawRepresentation: keyData)
        return try key.signature(for: data).derRepresentation
    }

    static func delete(_ passkey: Passkey) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: passkey.id
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - WebAuthn encoding

/// The byte formats a WebAuthn authenticator returns (W3C WebAuthn Level 3, CTAP2 canonical CBOR).
enum WebAuthn {
    /// ArcX passkeys are device-bound: not backup-eligible, never synced.
    static let flagUserPresent: UInt8 = 0x01
    static let flagUserVerified: UInt8 = 0x04
    static let flagAttestedData: UInt8 = 0x40
    /// COSE algorithm ES256 (ECDSA with P-256 and SHA-256), the only one ArcX offers.
    static let es256 = -7

    /// rpIdHash ‖ flags ‖ signCount ‖ [attestedCredentialData]. The sign count stays 0, which tells
    /// sites this authenticator doesn't count (as Apple's passkeys do).
    static func authenticatorData(rpID: String, flags: UInt8, attestedCredential: Data? = nil) -> Data {
        var data = Data(SHA256.hash(data: Data(rpID.utf8)))
        data.append(flags)
        data.append(contentsOf: [0, 0, 0, 0])
        if let attestedCredential { data.append(attestedCredential) }
        return data
    }

    /// aaguid (zeros: no attestation) ‖ credentialIdLength ‖ credentialId ‖ COSE public key.
    static func attestedCredentialData(credentialID: Data, publicKey: P256.Signing.PublicKey) -> Data {
        var data = Data(count: 16)
        data.append(UInt8(credentialID.count >> 8))
        data.append(UInt8(credentialID.count & 0xFF))
        data.append(credentialID)
        data.append(coseKey(publicKey))
        return data
    }

    /// COSE_Key {1: 2 (EC2), 3: -7 (ES256), -1: 1 (P-256), -2: x, -3: y}.
    static func coseKey(_ publicKey: P256.Signing.PublicKey) -> Data {
        let raw = publicKey.rawRepresentation
        return CBOR.map([
            (CBOR.int(1), CBOR.int(2)),
            (CBOR.int(3), CBOR.int(es256)),
            (CBOR.int(-1), CBOR.int(1)),
            (CBOR.int(-2), CBOR.bytes(raw.prefix(32))),
            (CBOR.int(-3), CBOR.bytes(raw.suffix(32)))
        ])
    }

    /// {"fmt": "none", "attStmt": {}, "authData": …}
    static func attestationObject(authenticatorData: Data) -> Data {
        CBOR.map([
            (CBOR.text("fmt"), CBOR.text("none")),
            (CBOR.text("attStmt"), CBOR.map([])),
            (CBOR.text("authData"), CBOR.bytes(authenticatorData))
        ])
    }

    /// The JSON the site verifies. Keys are in the order browsers emit them.
    static func clientDataJSON(type: String, challenge: Data, origin: String) -> Data {
        let json = "{\"type\":\"\(type)\",\"challenge\":\"\(challenge.base64URLEncodedString())\","
            + "\"origin\":\"\(jsonEscaped(origin))\",\"crossOrigin\":false}"
        return Data(json.utf8)
    }

    /// An RP ID must be the page's host or a parent domain of it, but never a public suffix
    /// such as "com" or "co.uk" (approximated like `URLParser.siteKey`).
    static func isValidRPID(_ rpID: String, forHost host: String) -> Bool {
        let rp = rpID.lowercased(), page = host.lowercased()
        guard !rp.isEmpty, page == rp || page.hasSuffix("." + rp) else { return false }
        if rp == "localhost" { return true }
        let labels = rp.split(separator: ".")
        guard labels.count >= 2 else { return false }
        if labels.count == 2, labels[1].count == 2, labels[0].count <= 3 { return false }
        return true
    }

    private static func jsonEscaped(_ string: String) -> String {
        string.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }
}

/// Just enough CBOR for WebAuthn: unsigned/negative integers, byte and text strings, maps.
/// Map entries are written in the order given, which callers keep canonical.
enum CBOR {
    static func int(_ value: Int) -> Data {
        value >= 0 ? head(major: 0, UInt64(value)) : head(major: 1, UInt64(-1 - value))
    }

    static func bytes(_ value: Data) -> Data {
        head(major: 2, UInt64(value.count)) + value
    }

    static func text(_ value: String) -> Data {
        let utf8 = Data(value.utf8)
        return head(major: 3, UInt64(utf8.count)) + utf8
    }

    static func map(_ entries: [(Data, Data)]) -> Data {
        entries.reduce(head(major: 5, UInt64(entries.count))) { $0 + $1.0 + $1.1 }
    }

    private static func head(major: UInt8, _ value: UInt64) -> Data {
        let type = major << 5
        switch value {
        case 0..<24:
            return Data([type | UInt8(value)])
        case 24...0xFF:
            return Data([type | 24, UInt8(value)])
        case 0x100...0xFFFF:
            return Data([type | 25, UInt8(value >> 8), UInt8(value & 0xFF)])
        case 0x10000...0xFFFF_FFFF:
            return Data([type | 26] + (0..<4).reversed().map { UInt8((value >> ($0 * 8)) & 0xFF) })
        default:
            return Data([type | 27] + (0..<8).reversed().map { UInt8((value >> ($0 * 8)) & 0xFF) })
        }
    }
}

extension Data {
    init?(base64URLEncoded string: String) {
        var base64 = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }

    func base64URLEncodedString() -> String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
