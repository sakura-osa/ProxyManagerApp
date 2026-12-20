import Foundation
import Darwin

public enum PrivilegedHelperConfiguration {
    public static let serviceIdentifier = "com.sakura-osa.ProxyManagerApp.PrivilegedHelper"
    public static let servicePlistName = "com.sakura-osa.ProxyManagerApp.PrivilegedHelper.plist"
    public static let clientIdentifier = "com.sakura-osa.ProxyManagerApp"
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
              ["http", "https", "file"].contains(url.scheme?.lowercased() ?? ""),
              url.scheme?.lowercased() == "file" || !(url.host ?? "").isEmpty
        else { return false }
        return true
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
