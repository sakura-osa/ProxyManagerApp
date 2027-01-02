import XCTest
@testable import ProxyManagerApp

final class LocalProxyHostTests: XCTestCase {
    func testAmbiguousIconStatesUseProfileTypeArtwork() {
        XCTAssertEqual(ProxyIconState.enabled.fileStem(manualContext: false), "pac_on")
        XCTAssertEqual(ProxyIconState.enabled.fileStem(manualContext: true), "pac_on")
        XCTAssertEqual(ProxyIconState.manual.fileStem(manualContext: false), "man_on")
        XCTAssertEqual(ProxyIconState.manual.fileStem(manualContext: true), "man_on")
        XCTAssertEqual(ProxyIconState.disabled.fileStem(manualContext: false), "pac_off")
        XCTAssertEqual(ProxyIconState.disabled.fileStem(manualContext: true), "man_off")
        XCTAssertEqual(ProxyIconState.mixed.fileStem(manualContext: false), "pac_warn")
        XCTAssertEqual(ProxyIconState.mixed.fileStem(manualContext: true), "man_warn")
        XCTAssertEqual(ProxyIconState.unknown.fileStem(manualContext: false), "pac_unknown")
        XCTAssertEqual(ProxyIconState.unknown.fileStem(manualContext: true), "man_unknown")
    }

    func testRecognizesLoopbackHostForms() {
        XCTAssertTrue(NetworkSetup.isLocalProxyHost("127.0.0.1", localAddresses: []))
        XCTAssertTrue(NetworkSetup.isLocalProxyHost("127.12.34.56", localAddresses: []))
        XCTAssertTrue(NetworkSetup.isLocalProxyHost("[::1]", localAddresses: []))
        XCTAssertTrue(NetworkSetup.isLocalProxyHost("localhost.", localAddresses: []))
    }

    func testRecognizesAnAddressAssignedToThisMachine() {
        XCTAssertTrue(NetworkSetup.isLocalProxyHost("192.168.1.24", localAddresses: ["192.168.1.24"]))
    }

    func testDoesNotRecognizeRemoteOrInvalidAddresses() {
        XCTAssertFalse(NetworkSetup.isLocalProxyHost("192.168.1.24", localAddresses: []))
        XCTAssertFalse(NetworkSetup.isLocalProxyHost("127.invalid", localAddresses: []))
        XCTAssertFalse(NetworkSetup.isLocalProxyHost("proxy.example.com", localAddresses: []))
    }

    func testPrivacyNotificationMessageIncludesHostAndIsLocalized() {
        let defaults = UserDefaults.standard
        let previousLanguage = defaults.string(forKey: "language")
        defer {
            if let previousLanguage {
                defaults.set(previousLanguage, forKey: "language")
            } else {
                defaults.removeObject(forKey: "language")
            }
        }

        let notification = PrivacyRemoteNotification(
            checkType: "dns_leak",
            result: "failed",
            completedAt: Date(timeIntervalSince1970: 0),
            summary: "",
            stableId: "test",
            hostName: "mac-mini",
            ipAddress: "192.0.2.10"
        )

        defaults.set("en", forKey: "language")
        let englishMessage = notification.formatMessage()
        XCTAssertTrue(englishMessage.contains("Check: DNS Leak"))
        XCTAssertTrue(englishMessage.contains("Result: Failed"))
        XCTAssertTrue(englishMessage.contains("Hostname: mac-mini"))
        XCTAssertTrue(englishMessage.contains("IP: 192.0.2.10"))

        defaults.set("zh-Hans", forKey: "language")
        let chineseMessage = notification.formatMessage()
        XCTAssertTrue(chineseMessage.contains("检查：DNS 泄漏"))
        XCTAssertTrue(chineseMessage.contains("结果：失败"))
        XCTAssertTrue(chineseMessage.contains("主机名：mac-mini"))
        XCTAssertTrue(chineseMessage.contains("IP：192.0.2.10"))
    }
}
