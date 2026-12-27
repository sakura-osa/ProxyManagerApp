import Foundation
import Darwin
import Security
import PrivilegedHelperKit

private final class PrivilegedHelperService: NSObject, NSXPCListenerDelegate, PrivilegedHelperProtocol {
    private let listener: NSXPCListener

    override init() {
        listener = NSXPCListener(machServiceName: PrivilegedHelperConfiguration.serviceIdentifier)
        super.init()
        listener.delegate = self
    }

    func run() {
        listener.resume()
        RunLoop.current.run()
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier != 0 else {
            NSLog("ProxyManagerPrivilegedHelper: reject connection (client is root)")
            return false
        }
        guard Self.isAuthorizedClient(processIdentifier: connection.processIdentifier) else {
            return false
        }
        // Enforce client code-signing identifier on the live connection as a second line of defense.
        connection.setCodeSigningRequirement(
            "identifier \"\(PrivilegedHelperConfiguration.clientIdentifier)\""
        )
        connection.exportedInterface = NSXPCInterface(with: PrivilegedHelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    /// Accept only the ProxyManagerApp client that ships this helper, installed under
    /// root-protected /Applications/ProxyManagerApp.app.
    private static func isAuthorizedClient(processIdentifier: pid_t) -> Bool {
        guard let clientCode = guestCode(for: processIdentifier) else {
            NSLog("ProxyManagerPrivilegedHelper: reject pid=%d (no SecCode)", processIdentifier)
            return false
        }
        guard let clientPath = path(for: clientCode) else {
            NSLog("ProxyManagerPrivilegedHelper: reject pid=%d (no path)", processIdentifier)
            return false
        }
        let clientURL = URL(fileURLWithPath: clientPath).standardizedFileURL.resolvingSymlinksInPath()

        // Signing identifier must match the app (ad-hoc builds set this via codesign --identifier).
        let clientId = signingIdentifier(for: clientCode) ?? ""
        guard clientId == PrivilegedHelperConfiguration.clientIdentifier else {
            NSLog(
                "ProxyManagerPrivilegedHelper: reject pid=%d id=%@ (want %@) path=%@",
                processIdentifier,
                clientId as NSString,
                PrivilegedHelperConfiguration.clientIdentifier as NSString,
                clientURL.path as NSString
            )
            return false
        }

        // Client must live inside /Applications/ProxyManagerApp.app (bundle or any nested binary).
        let expectedBundle = URL(fileURLWithPath: "/Applications/ProxyManagerApp.app")
            .standardizedFileURL
            .resolvingSymlinksInPath()
        let expectedPath = expectedBundle.path
        let clientPathNormalized = clientURL.path
        let underBundle =
            clientPathNormalized == expectedPath
            || clientPathNormalized.hasPrefix(expectedPath + "/")
        guard underBundle else {
            NSLog(
                "ProxyManagerPrivilegedHelper: reject pid=%d path=%@ (not under %@)",
                processIdentifier,
                clientPathNormalized as NSString,
                expectedPath as NSString
            )
            return false
        }

        // Helper itself must still be the nested LaunchServices binary under that same bundle.
        guard let helperCode = selfCode(),
              let helperPath = path(for: helperCode)
        else {
            NSLog("ProxyManagerPrivilegedHelper: reject (cannot resolve self path)")
            return false
        }
        let helperURL = URL(fileURLWithPath: helperPath).standardizedFileURL.resolvingSymlinksInPath()
        guard helperURL.lastPathComponent == "ProxyManagerPrivilegedHelper",
              helperURL.path.hasPrefix(expectedPath + "/")
        else {
            NSLog(
                "ProxyManagerPrivilegedHelper: reject (helper path unexpected): %@",
                helperURL.path as NSString
            )
            return false
        }

        let mainExe = expectedBundle.appendingPathComponent("Contents/MacOS/ProxyManagerApp").path
        let rootOK =
            isRootProtected(path: expectedPath)
            && isRootProtected(path: mainExe)
            && isRootProtected(path: helperURL.path)
        guard rootOK else {
            NSLog(
                "ProxyManagerPrivilegedHelper: reject pid=%d (not root-protected) app=%@ helper=%@",
                processIdentifier,
                expectedPath as NSString,
                helperURL.path as NSString
            )
            return false
        }
        return true
    }

    private static func selfCode() -> SecCode? {
        var code: SecCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess else { return nil }
        return code
    }

    private static func guestCode(for processIdentifier: pid_t) -> SecCode? {
        var code: SecCode?
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: processIdentifier)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess else { return nil }
        return code
    }

    private static func path(for code: SecCode) -> String? {
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return nil }
        var path: CFURL?
        guard SecCodeCopyPath(staticCode, [], &path) == errSecSuccess,
              let path
        else { return nil }
        return (path as URL).path
    }

    private static func signingIdentifier(for code: SecCode) -> String? {
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let info = info as? [String: Any]
        else { return nil }
        return info[kSecCodeInfoIdentifier as String] as? String
    }

    private static func isRootProtected(path: String) -> Bool {
        let components = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().pathComponents
        var current = URL(fileURLWithPath: "/")
        for component in components.dropFirst() {
            current.appendPathComponent(component)
            var metadata = stat()
            guard lstat(current.path, &metadata) == 0,
                  metadata.st_uid == 0,
                  (metadata.st_mode & mode_t(current.path == "/Applications" ? S_IWOTH : S_IWGRP | S_IWOTH)) == 0
            else { return false }
        }
        return true
    }

    func execute(_ request: Data, withReply reply: @escaping (Data) -> Void) {
        let response: PrivilegedHelperResponse
        do {
            guard request.count <= 256 * 1024 else {
                throw HelperError.invalidRequest
            }
            let commands = try JSONDecoder().decode([PrivilegedHelperCommand].self, from: request)
            guard !commands.isEmpty, commands.count <= 512 else {
                throw HelperError.invalidRequest
            }
            let services = try Self.availableServices()
            guard commands.allSatisfy({ PrivilegedCommandValidator.isValid($0, services: services) }) else {
                throw HelperError.invalidRequest
            }
            response = try Self.run(commands)
        } catch {
            response = PrivilegedHelperResponse(error: error.localizedDescription)
        }
        reply((try? JSONEncoder().encode(response)) ?? Data())
    }

    private static func availableServices() throws -> Set<String> {
        let output = try runProcess(arguments: ["-listallnetworkservices"])
        return Set(output
            .components(separatedBy: .newlines)
            .dropFirst()
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && !$0.hasPrefix("*") })
    }

    private static func run(_ commands: [PrivilegedHelperCommand]) throws -> PrivilegedHelperResponse {
        for command in commands {
            do {
                _ = try runProcess(arguments: command.arguments)
            } catch {
                throw HelperError.commandFailed(command.arguments[0], error.localizedDescription)
            }
        }
        return PrivilegedHelperResponse()
    }

    private static func runProcess(arguments: [String]) throws -> String {
        let process = Process()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        process.arguments = arguments
        process.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard process.terminationStatus == 0 else {
            throw HelperError.processFailed(text.isEmpty ? "networksetup exited with status \(process.terminationStatus)." : text)
        }
        return text
    }
}

private enum HelperError: LocalizedError {
    case invalidRequest
    case processFailed(String)
    case commandFailed(String, String)

    var errorDescription: String? {
        switch self {
        case .invalidRequest:
            return "The privileged helper rejected an invalid network configuration request."
        case .processFailed(let message):
            return message
        case .commandFailed(let command, let message):
            return "\(command): \(message)"
        }
    }
}

PrivilegedHelperService().run()
