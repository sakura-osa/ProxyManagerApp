import XCTest
@testable import ProxyManagerApp

final class LocalProxyHostTests: XCTestCase {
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
}
