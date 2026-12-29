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
        guard connection.effectiveUserIdentifier != 0,
              Self.isAuthorizedClient(processIdentifier: connection.processIdentifier)
        else { return false }
        connection.setCodeSigningRequirement(
            "identifier \"\(PrivilegedHelperConfiguration.clientIdentifier)\""
        )
        connection.exportedInterface = NSXPCInterface(with: PrivilegedHelperProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    private static func isAuthorizedClient(processIdentifier: pid_t) -> Bool {
        guard let helperPath = codePath(selfProcess: true),
              let clientPath = codePath(for: processIdentifier)
        else { return false }
        let helperURL = URL(fileURLWithPath: helperPath).standardizedFileURL.resolvingSymlinksInPath()
        let clientURL = URL(fileURLWithPath: clientPath).standardizedFileURL.resolvingSymlinksInPath()
        guard helperURL.lastPathComponent == "ProxyManagerPrivilegedHelper" else { return false }
        // Helper: App.app/Contents/Library/LaunchServices/ProxyManagerPrivilegedHelper
        let appBundleURL = helperURL
            .deletingLastPathComponent() // LaunchServices
            .deletingLastPathComponent() // Library
            .deletingLastPathComponent() // Contents
            .deletingLastPathComponent() // App.app
        let appPath = appBundleURL.path
        let clientPathNormalized = clientURL.path
        // SecCodeCopyPath may return the .app or Contents/MacOS/ProxyManagerApp after upgrades.
        let clientUnderApp =
            clientPathNormalized == appPath
            || clientPathNormalized.hasPrefix(appPath + "/")
        return clientUnderApp
            && appBundleURL.deletingLastPathComponent().path == "/Applications"
            && isRootProtected(path: appBundleURL.path)
            && isRootProtected(path: appBundleURL.appendingPathComponent("Contents/MacOS/ProxyManagerApp").path)
            && isRootProtected(path: helperURL.path)
    }

    private static func codePath(for processIdentifier: pid_t? = nil, selfProcess: Bool = false) -> String? {
        var code: SecCode?
        let status: OSStatus
        if selfProcess {
            status = SecCodeCopySelf([], &code)
        } else if let processIdentifier {
            let attributes = [kSecGuestAttributePid as String: NSNumber(value: processIdentifier)] as CFDictionary
            status = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
        } else {
            return nil
        }
        guard status == errSecSuccess, let code else { return nil }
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

    func getBuildIdentity(withReply reply: @escaping (String) -> Void) {
        reply(PrivilegedHelperConfiguration.buildIdentity)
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
