import XCTest
@testable import ArcX

@MainActor
final class SitePermissionTests: XCTestCase {
    func testOriginKeyNormalisesCaseAndDefaultPorts() {
        XCTAssertEqual(SiteOrigin.key(scheme: "HTTPS", host: "Meet.Example.com", port: 443), "https://meet.example.com")
        XCTAssertEqual(SiteOrigin.key(scheme: "https", host: "meet.example.com", port: 0), "https://meet.example.com")
        XCTAssertEqual(SiteOrigin.key(scheme: "http", host: "localhost", port: 8080), "http://localhost:8080")
    }

    func testDifferentSchemesHostsAndPortsAreDifferentOrigins() {
        let keys: Set<String> = [
            SiteOrigin.key(scheme: "https", host: "example.com", port: 0),
            SiteOrigin.key(scheme: "https", host: "www.example.com", port: 0),
            SiteOrigin.key(scheme: "http", host: "example.com", port: 0),
            SiteOrigin.key(scheme: "https", host: "example.com", port: 8443)
        ]
        XCTAssertEqual(keys.count, 4)
    }

    func testOriginKeyFromURLOnlyForWebPages() {
        XCTAssertEqual(SiteOrigin.key(for: URL(string: "https://example.com/a?b=1#c")), "https://example.com")
        XCTAssertNil(SiteOrigin.key(for: URL(string: "file:///tmp/x.html")))
        XCTAssertNil(SiteOrigin.key(for: URL(string: "about:blank")))
        XCTAssertNil(SiteOrigin.key(for: nil))
    }

    func testNoDecisionByDefault() {
        let store = SitePermissionStore(persists: false)
        XCTAssertNil(store.decision(.camera, origin: "https://a.com", profile: UUID()))
    }

    func testDecisionsAreScopedToProfileOriginAndPermission() {
        let store = SitePermissionStore(persists: false)
        let work = UUID(), personal = UUID()
        store.set(.allow, for: .camera, origin: "https://a.com", profile: work)
        XCTAssertEqual(store.decision(.camera, origin: "https://a.com", profile: work), .allow)
        XCTAssertNil(store.decision(.camera, origin: "https://a.com", profile: personal), "another profile must not see it")
        XCTAssertNil(store.decision(.camera, origin: "https://b.com", profile: work), "another site must not inherit it")
        XCTAssertNil(store.decision(.microphone, origin: "https://a.com", profile: work), "another permission must not inherit it")
    }

    func testChangingAndClearingADecision() {
        let store = SitePermissionStore(persists: false)
        let profile = UUID()
        store.set(.allow, for: .location, origin: "https://a.com", profile: profile)
        store.set(.deny, for: .location, origin: "https://a.com", profile: profile)
        XCTAssertEqual(store.decision(.location, origin: "https://a.com", profile: profile), .deny)
        store.set(nil, for: .location, origin: "https://a.com", profile: profile)
        XCTAssertNil(store.decision(.location, origin: "https://a.com", profile: profile))
        XCTAssertTrue(store.data.decisions.isEmpty, "clearing the last decision leaves no empty entries")
    }

    func testResetSiteAndForgetProfile() {
        let store = SitePermissionStore(persists: false)
        let profile = UUID()
        store.set(.allow, for: .camera, origin: "https://a.com", profile: profile)
        store.set(.deny, for: .notifications, origin: "https://a.com", profile: profile)
        store.set(.allow, for: .camera, origin: "https://b.com", profile: profile)
        store.resetSite(origin: "https://a.com", profile: profile)
        XCTAssertNil(store.decision(.camera, origin: "https://a.com", profile: profile))
        XCTAssertEqual(store.decision(.camera, origin: "https://b.com", profile: profile), .allow)
        store.forgetProfile(profile)
        XCTAssertNil(store.decision(.camera, origin: "https://b.com", profile: profile))
    }

    func testDataSurvivesEncodingForRestart() throws {
        var data = SitePermissionData()
        data.decisions["P"] = ["https://a.com": ["camera": .allow, "location": .deny]]
        let decoded = try JSONDecoder().decode(SitePermissionData.self, from: JSONEncoder().encode(data))
        XCTAssertEqual(decoded, data)
    }

    func testSessionAllowIsNotSavedAndDiesWithReset() {
        let store = SitePermissionStore(persists: false)
        let profile = UUID()
        store.allowForSession(.clipboard, origin: "https://a.com", profile: profile)
        XCTAssertEqual(store.decision(.clipboard, origin: "https://a.com", profile: profile), .allow)
        XCTAssertNil(store.savedDecision(.clipboard, origin: "https://a.com", profile: profile))
        XCTAssertTrue(store.data.decisions.isEmpty)
        store.resetSite(origin: "https://a.com", profile: profile)
        XCTAssertNil(store.decision(.clipboard, origin: "https://a.com", profile: profile))
    }

    func testScreenSharingIsNeverSavedAsAllowInTheControls() {
        XCTAssertFalse(SitePermission.screenSharing.canBeSavedAsAllow)
        XCTAssertTrue(SitePermission.clipboard.canBeSavedAsAllow)
    }
}
