#!/usr/bin/env swift
// Signing keys for Wren's one-click updater (Ed25519, CryptoKit only).
//
//   swift scripts/update-signing.swift generate          prints a new key pair
//   swift scripts/update-signing.swift sign <file>       prints the signature of <file>
//                                                        (reads the private key from the
//                                                        WREN_UPDATE_PRIVATE_KEY environment variable)
//
// Keep the private key secret: add it to GitHub as the repository secret WREN_UPDATE_PRIVATE_KEY.
// The public key goes into UpdateSigning.publicKeyBase64 in the app.
import Foundation
import CryptoKit

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: update-signing.swift generate | sign <file>\n".utf8))
    exit(2)
}

switch arguments[1] {
case "generate":
    let key = Curve25519.Signing.PrivateKey()
    print("PRIVATE KEY (secret, for the GitHub secret WREN_UPDATE_PRIVATE_KEY):")
    print(key.rawRepresentation.base64EncodedString())
    print("")
    print("PUBLIC KEY (goes into the app, safe to share):")
    print(key.publicKey.rawRepresentation.base64EncodedString())
case "sign":
    guard arguments.count == 3,
          let secret = ProcessInfo.processInfo.environment["WREN_UPDATE_PRIVATE_KEY"],
          let raw = Data(base64Encoded: secret.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? Curve25519.Signing.PrivateKey(rawRepresentation: raw),
          let data = try? Data(contentsOf: URL(fileURLWithPath: arguments[2])) else {
        FileHandle.standardError.write(Data("could not read the key or the file\n".utf8))
        exit(1)
    }
    let signature = try key.signature(for: data)
    print(signature.base64EncodedString())
default:
    exit(2)
}
