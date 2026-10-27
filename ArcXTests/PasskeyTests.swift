import XCTest
import CryptoKit
@testable import ArcX

/// ArcX's own passkeys must produce byte-exact WebAuthn structures, or sites reject them.
final class PasskeyTests: XCTestCase {
    func testBase64URLRoundTripWithoutPadding() {
        let data = Data([0xFB, 0xFF, 0xBF, 0x00, 0x01])
        let encoded = data.base64URLEncodedString()
        XCTAssertEqual(encoded, "-_-_AAE")
        XCTAssertEqual(Data(base64URLEncoded: encoded), data)
    }

    func testCBORHeads() {
        XCTAssertEqual(CBOR.int(1), Data([0x01]))
        XCTAssertEqual(CBOR.int(24), Data([0x18, 0x18]))
        XCTAssertEqual(CBOR.int(-1), Data([0x20]))
        XCTAssertEqual(CBOR.int(-7), Data([0x26]))
        XCTAssertEqual(CBOR.int(1000), Data([0x19, 0x03, 0xE8]))
        XCTAssertEqual(CBOR.text("fmt"), Data([0x63, 0x66, 0x6D, 0x74]))
        XCTAssertEqual(CBOR.bytes(Data(count: 32)).prefix(2), Data([0x58, 0x20]))
        XCTAssertEqual(CBOR.map([]), Data([0xA0]))
    }

    func testCOSEKeyIsCanonicalES256() {
        let key = P256.Signing.PrivateKey().publicKey
        let cose = WebAuthn.coseKey(key)
        XCTAssertEqual(cose.count, 77)
        XCTAssertEqual(Array(cose.prefix(10)), [0xA5, 0x01, 0x02, 0x03, 0x26, 0x20, 0x01, 0x21, 0x58, 0x20])
        XCTAssertEqual(cose.subdata(in: 10..<42), key.rawRepresentation.prefix(32))
        XCTAssertEqual(Array(cose.subdata(in: 42..<45)), [0x22, 0x58, 0x20])
        XCTAssertEqual(cose.subdata(in: 45..<77), key.rawRepresentation.suffix(32))
    }

    func testRegistrationAuthenticatorDataLayout() {
        let key = P256.Signing.PrivateKey().publicKey
        let credentialID = Data(repeating: 7, count: 32)
        let attested = WebAuthn.attestedCredentialData(credentialID: credentialID, publicKey: key)
        let data = WebAuthn.authenticatorData(rpID: "example.com", flags: 0x45, attestedCredential: attested)

        XCTAssertEqual(data.prefix(32), Data(SHA256.hash(data: Data("example.com".utf8))))
        XCTAssertEqual(data[32], 0x45)
        XCTAssertEqual(Array(data.subdata(in: 33..<37)), [0, 0, 0, 0])
        XCTAssertEqual(data.subdata(in: 37..<53), Data(count: 16))
        XCTAssertEqual(Array(data.subdata(in: 53..<55)), [0x00, 0x20])
        XCTAssertEqual(data.subdata(in: 55..<87), credentialID)
        XCTAssertEqual(data.count, 87 + 77)

        let object = WebAuthn.attestationObject(authenticatorData: data)
        XCTAssertEqual(object.prefix(1), Data([0xA3]))
        XCTAssertEqual(object.suffix(data.count), data)
    }

    func testAssertionSignatureVerifiesWithRegisteredKey() throws {
        let key = P256.Signing.PrivateKey()
        let authenticatorData = WebAuthn.authenticatorData(rpID: "github.com", flags: 0x05)
        XCTAssertEqual(authenticatorData.count, 37)
        let clientData = WebAuthn.clientDataJSON(type: "webauthn.get", challenge: Data([1, 2, 3]), origin: "https://github.com")
        var signed = authenticatorData
        signed.append(Data(SHA256.hash(data: clientData)))

        let der = try key.signature(for: signed).derRepresentation
        let signature = try P256.Signing.ECDSASignature(derRepresentation: der)
        XCTAssertTrue(key.publicKey.isValidSignature(signature, for: signed))
    }

    func testClientDataJSON() throws {
        let data = WebAuthn.clientDataJSON(type: "webauthn.create", challenge: Data([0xFB, 0xFF]), origin: "https://example.com")
        let json = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["type"] as? String, "webauthn.create")
        XCTAssertEqual(json["challenge"] as? String, "-_8")
        XCTAssertEqual(json["origin"] as? String, "https://example.com")
        XCTAssertEqual(json["crossOrigin"] as? Bool, false)
    }

    func testRPIDMustBeTheHostOrARegistrableParent() {
        XCTAssertTrue(WebAuthn.isValidRPID("github.com", forHost: "github.com"))
        XCTAssertTrue(WebAuthn.isValidRPID("google.com", forHost: "accounts.google.com"))
        XCTAssertTrue(WebAuthn.isValidRPID("bbc.co.uk", forHost: "account.bbc.co.uk"))
        XCTAssertTrue(WebAuthn.isValidRPID("localhost", forHost: "localhost"))
        XCTAssertFalse(WebAuthn.isValidRPID("evil.com", forHost: "github.com"))
        XCTAssertFalse(WebAuthn.isValidRPID("hub.com", forHost: "github.com"))
        XCTAssertFalse(WebAuthn.isValidRPID("com", forHost: "github.com"))
        XCTAssertFalse(WebAuthn.isValidRPID("co.uk", forHost: "bbc.co.uk"))
        XCTAssertFalse(WebAuthn.isValidRPID("", forHost: "github.com"))
    }
}
