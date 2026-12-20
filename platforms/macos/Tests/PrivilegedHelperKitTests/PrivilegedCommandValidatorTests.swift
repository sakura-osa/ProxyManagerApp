import XCTest
@testable import PrivilegedHelperKit

final class PrivilegedCommandValidatorTests: XCTestCase {
    private let services: Set<String> = ["Wi-Fi"]

    func testAcceptsSupportedProxyAndDNSCommands() {
        let commands = [
            ["-setwebproxy", "Wi-Fi", "proxy.example.com", "8080"],
            ["-setautoproxyurl", "Wi-Fi", "https://proxy.example.com/proxy.pac"],
            ["-setdnsservers", "Wi-Fi", "192.0.2.1", "2001:db8::1"],
            ["-setdnsservers", "Wi-Fi", "proxy.example.com"],
            ["-setdnsservers", "Wi-Fi", "Empty"],
            ["-setproxybypassdomains", "Wi-Fi", "*.local", "192.168.0.0/16"]
        ]

        for arguments in commands {
            XCTAssertTrue(PrivilegedCommandValidator.isValid(
                PrivilegedHelperCommand(arguments: arguments),
                services: services
            ), "\(arguments)")
        }
    }

    func testRejectsUnknownCommandsAndUnsafeArguments() {
        let commands = [
            ["-listallnetworkservices"],
            ["-setwebproxy", "Wi-Fi", "proxy.example.com;touch /tmp/pwned", "8080"],
            ["-setwebproxystate", "Wi-Fi", "yes"],
            ["-setdnsservers", "Wi-Fi", "invalid dns"],
            ["-setwebproxystate", "Other Service", "on"]
        ]

        for arguments in commands {
            XCTAssertFalse(PrivilegedCommandValidator.isValid(
                PrivilegedHelperCommand(arguments: arguments),
                services: services
            ), "\(arguments)")
        }
    }
}
