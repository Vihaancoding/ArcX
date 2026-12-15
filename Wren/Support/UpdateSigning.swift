import Foundation
import CryptoKit

/// Checks that an update was signed by the Wren release key. The release workflow signs
/// `Wren-X.Y.Z.zip` with a private Ed25519 key kept in a GitHub secret; the matching public key
/// is built into the app. A file that doesn't verify is never installed.
///
/// Until `publicKeyBase64` is filled in, `isConfigured` is false and Wren offers the disk image
/// instead of installing by itself. See scripts/update-signing.swift for how to make the key pair.
enum UpdateSigning {
    /// Base64 of the 32-byte Ed25519 public key. Safe to publish.
    static let publicKeyBase64 = "Mj2x5WnRImsNpVuQBPzLuZfFBytRxKuwU0/HDb1Oqts="

    static var isConfigured: Bool { publicKey(from: publicKeyBase64) != nil }

    static func publicKey(from base64: String) -> Curve25519.Signing.PublicKey? {
        guard let data = Data(base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines)),
              data.count == 32 else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: data)
    }

    /// True when `signatureBase64` is a valid signature of `data` by the key.
    static func isValid(signatureBase64: String, for data: Data, publicKeyBase64: String = UpdateSigning.publicKeyBase64) -> Bool {
        guard let key = publicKey(from: publicKeyBase64),
              let signature = Data(base64Encoded: signatureBase64.trimmingCharacters(in: .whitespacesAndNewlines)),
              signature.count == 64 else { return false }
        return key.isValidSignature(signature, for: data)
    }
}
