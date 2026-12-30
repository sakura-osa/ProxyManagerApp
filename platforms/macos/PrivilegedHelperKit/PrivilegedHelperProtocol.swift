import Foundation
import Darwin

public enum PrivilegedHelperConfiguration {
    public static let serviceIdentifier = "com.sakura-osa.ProxyManagerApp.PrivilegedHelper"
    public static let servicePlistName = "com.sakura-osa.ProxyManagerApp.PrivilegedHelper.plist"
    public static let clientIdentifier = "com.sakura-osa.ProxyManagerApp"

    /// Build identity embedded in both the helper binary and the app at compile/link time.
    /// Must change whenever the privileged helper executable changes.
    /// Override at build time with -DHELPER_BUILD_ID=... or by editing this constant before a helper change.
    public static let buildIdentity: String = {
        if let env = ProcessInfo.processInfo.environment["HELPER_BUILD_ID"], !env.isEmpty {
            return env
        }
        // Default identity tied to the helper protocol revision; bump when helper code changes.
        return "helper-build-20261229-001"
    }()
}

public struct PrivilegedHelperCommand: Codable, Sendable {
    public let arguments: [String]

    public init(arguments: [String]) {
        self.arguments = arguments
    }
}

public struct PrivilegedHelperResponse: Codable, Sendable {
    public let error: String?

    public var succeeded: Bool { error == nil }

    public init(error: String? = nil) {
        self.error = error
    }
}

@objc public protocol PrivilegedHelperProtocol {
    func execute(_ request: Data, withReply reply: @escaping (Data) -> Void)
    /// Reports the build identity of the *running* helper process (not the on-disk binary).
    func getBuildIdentity(withReply reply: @escaping (String) -> Void)
}

public enum PrivilegedCommandValidator {
    private static let executableFlags: Set<String> = [
        "-setwebproxy", "-setwebproxystate",
        "-setsecurewebproxy", "-setsecurewebproxystate",
        "-setsocksfirewallproxy", "-setsocksfirewallproxystate",
        "-setautoproxyurl", "-setautoproxystate", "-setproxyautodiscovery",
        "-setdnsservers", "-setproxybypassdomains"
    ]

    public static func isValid(_ command: PrivilegedHelperCommand, services: Set<String>) -> Bool {
        let args = command.arguments
        guard let flag = args.first, executableFlags.contains(flag),
              args.count >= 2, args.count <= 1024,
              let service = args.dropFirst().first, services.contains(service),
              args.allSatisfy({ !$0.isEmpty && $0.utf8.count <= 4096 && !containsControlCharacters($0) })
        else { return false }

        switch flag {
        case "-setwebproxy", "-setsecurewebproxy", "-setsocksfirewallproxy":
            return args.count == 4 && validHost(args[2]) && validPort(args[3])
        case "-setwebproxystate", "-setsecurewebproxystate", "-setsocksfirewallproxystate",
             "-setautoproxystate", "-setproxyautodiscovery":
            return args.count == 3 && ["on", "off"].contains(args[2])
        case "-setautoproxyurl":
            return args.count == 3 && validPACURL(args[2])
        case "-setdnsservers":
            let servers = Array(args.dropFirst(2))
            return servers == ["Empty"] || (!servers.isEmpty && servers.allSatisfy {
                isIPAddress($0) || validHost($0)
            })
        case "-setproxybypassdomains":
            let domains = args.dropFirst(2)
            return !domains.isEmpty && domains.allSatisfy(validBypassEntry)
        default:
            return false
        }
    }

    private static func validPort(_ value: String) -> Bool {
        guard let port = Int(value) else { return false }
        return (1...65535).contains(port)
    }

    private static func validHost(_ value: String) -> Bool {
        guard value.utf8.count <= 253 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._:")
        return value.unicodeScalars.allSatisfy(allowed.contains)
    }

    private static func validPACURL(_ value: String) -> Bool {
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased()
        else { return false }

        switch scheme {
        case "http", "https":
            return !(url.host ?? "").isEmpty
        case "file":
            // Local PAC only under the app's Application Support folder (no arbitrary paths).
            return isAllowedLocalPACFile(url)
        default:
            return false
        }
    }

    /// Accepts `file://` only when the resolved path is under
    /// `…/Library/Application Support/ProxyManagerApp/` (or legacy ProxySwitcher).
    private static func isAllowedLocalPACFile(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        // Reject path traversal and empty paths
        if path.contains("..") || path.isEmpty { return false }
        let markers = [
            "/Library/Application Support/ProxyManagerApp/",
            "/Library/Application Support/ProxySwitcher/"
        ]
        return markers.contains { path.contains($0) }
    }

    private static func isIPAddress(_ value: String) -> Bool {
        var address = in6_addr()
        if value.withCString({ inet_pton(AF_INET6, $0, &address) }) == 1 { return true }
        var address4 = in_addr()
        return value.withCString { inet_pton(AF_INET, $0, &address4) } == 1
    }

    private static func validBypassEntry(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ".*:_/-"))
        return !value.isEmpty && value.unicodeScalars.allSatisfy(allowed.contains)
    }

    private static func containsControlCharacters(_ value: String) -> Bool {
        value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
}
