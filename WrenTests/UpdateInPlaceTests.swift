import XCTest
import CryptoKit
@testable import Wren

/// One-click updates: the signature check, unpacking, and picking the zip from a release.
final class UpdateInPlaceTests: XCTestCase {
    private var root: URL!
    private let privateKey = Curve25519.Signing.PrivateKey()
    private var publicKeyBase64: String { privateKey.publicKey.rawRepresentation.base64EncodedString() }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("wren-update-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    /// A tiny Wren.app (just an Info.plist and an executable), zipped the way the workflow does it.
    private func makeZip(bundleID: String = "local.test.wren", version: String = "9.9.9") throws -> URL {
        let app = root.appendingPathComponent("src/Wren.app/Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        let plist: [String: Any] = ["CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version,
                                    "CFBundleExecutable": "Wren", "CFBundlePackageType": "APPL"]
        try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Info.plist"))
        let executable = app.appendingPathComponent("MacOS/Wren")
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)

        let zip = root.appendingPathComponent("Wren-\(version).zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--keepParent", root.appendingPathComponent("src/Wren.app").path, zip.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)
        return zip
    }

    private func sign(_ zip: URL, with key: Curve25519.Signing.PrivateKey? = nil) throws -> String {
        try (key ?? privateKey).signature(for: Data(contentsOf: zip)).base64EncodedString()
    }

    func testSignatureChecks() throws {
        let data = Data("hello".utf8)
        let signature = try privateKey.signature(for: data).base64EncodedString()
        XCTAssertTrue(UpdateSigning.isValid(signatureBase64: signature, for: data, publicKeyBase64: publicKeyBase64))
        XCTAssertFalse(UpdateSigning.isValid(signatureBase64: signature, for: Data("hellp".utf8), publicKeyBase64: publicKeyBase64))
        let other = Curve25519.Signing.PrivateKey().publicKey.rawRepresentation.base64EncodedString()
        XCTAssertFalse(UpdateSigning.isValid(signatureBase64: signature, for: data, publicKeyBase64: other))
        XCTAssertFalse(UpdateSigning.isValid(signatureBase64: "nonsense", for: data, publicKeyBase64: publicKeyBase64))
        XCTAssertFalse(UpdateSigning.isValid(signatureBase64: signature, for: data, publicKeyBase64: ""), "no key, no updates")
    }

    func testValidUpdateIsUnpacked() throws {
        let zip = try makeZip()
        let app = try UpdateInPlace.prepare(zip: zip, signatureBase64: sign(zip), expectedVersion: "9.9.9",
                                            expectedBundleID: "local.test.wren", publicKeyBase64: publicKeyBase64,
                                            workDirectory: root)
        XCTAssertEqual(app.lastPathComponent, "Wren.app")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: app.appendingPathComponent("Contents/MacOS/Wren").path))
    }

    func testTamperedOrWronglySignedUpdateIsRefused() throws {
        let zip = try makeZip()
        let good = try sign(zip)
        XCTAssertThrowsError(try UpdateInPlace.prepare(
            zip: zip, signatureBase64: sign(zip, with: Curve25519.Signing.PrivateKey()), expectedVersion: "9.9.9",
            expectedBundleID: "local.test.wren", publicKeyBase64: publicKeyBase64, workDirectory: root)) {
            XCTAssertEqual($0 as? UpdateInPlace.Failure, .badSignature)
        }
        var bytes = try Data(contentsOf: zip)
        bytes[bytes.count / 2] ^= 0xFF
        try bytes.write(to: zip)
        XCTAssertThrowsError(try UpdateInPlace.prepare(
            zip: zip, signatureBase64: good, expectedVersion: "9.9.9",
            expectedBundleID: "local.test.wren", publicKeyBase64: publicKeyBase64, workDirectory: root)) {
            XCTAssertEqual($0 as? UpdateInPlace.Failure, .badSignature)
        }
    }

    func testWrongAppOrVersionIsRefused() throws {
        let zip = try makeZip()
        let signature = try sign(zip)
        XCTAssertThrowsError(try UpdateInPlace.prepare(
            zip: zip, signatureBase64: signature, expectedVersion: "9.9.9",
            expectedBundleID: "some.other.app", publicKeyBase64: publicKeyBase64, workDirectory: root))
        XCTAssertThrowsError(try UpdateInPlace.prepare(
            zip: zip, signatureBase64: signature, expectedVersion: "1.0.0",
            expectedBundleID: "local.test.wren", publicKeyBase64: publicKeyBase64, workDirectory: root))
    }

    func testOnlyAppsInApplicationsCanReplaceThemselves() {
        let home = URL(fileURLWithPath: "/Users/someone")
        XCTAssertFalse(UpdateInPlace.canReplace(bundleURL: URL(fileURLWithPath: "/Volumes/Wren 1.2.0/Wren.app"), home: home))
        XCTAssertFalse(UpdateInPlace.canReplace(bundleURL: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/ABC/d/Wren.app"), home: home))
        XCTAssertFalse(UpdateInPlace.canReplace(bundleURL: root.appendingPathComponent("Wren.app"), home: home))
    }

    func testReleaseWithSignedZipOffersIt() {
        func asset(_ name: String, size: Int = 1000) -> GitHubRelease.Asset {
            GitHubRelease.Asset(name: name, browserDownloadURL: URL(string: "https://github.com/Vihaancoding/Wren/releases/download/v1.2.0/\(name)")!, size: size)
        }
        let full = GitHubRelease(tagName: "v1.2.0", assets: [asset("Wren-1.2.0.dmg"), asset("Wren-1.2.0.dmg.sha256", size: 81),
                                                              asset("Wren-1.2.0.zip"), asset("Wren-1.2.0.zip.sig", size: 90)])
        XCTAssertEqual(UpdateDecision.update(from: full, currentVersion: "1.1.0")?.hasSignedZip, true)
        let unsigned = GitHubRelease(tagName: "v1.2.0", assets: [asset("Wren-1.2.0.dmg"), asset("Wren-1.2.0.dmg.sha256", size: 81),
                                                                  asset("Wren-1.2.0.zip")])
        XCTAssertEqual(UpdateDecision.update(from: unsigned, currentVersion: "1.1.0")?.hasSignedZip, false)
        XCTAssertEqual(UpdateDecision.update(from: unsigned, currentVersion: "1.1.0")?.canDownload, true)
    }
}
