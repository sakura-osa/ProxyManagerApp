import Foundation
import ServiceManagement
import PrivilegedHelperKit

enum PrivilegedHelperStatus: Equatable {
    case notRegistered
    case approvalRequired
    case enabled
    case unavailable

    var messageKey: String {
        switch self {
        case .notRegistered: return "privileged_helper_not_installed"
        case .approvalRequired: return "privileged_helper_approval_required"
        case .enabled: return "privileged_helper_ready"
        case .unavailable: return "privileged_helper_unavailable"
        }
    }
}

enum PrivilegedHelperClient {
    private static let servicePlist = PrivilegedHelperConfiguration.servicePlistName
    private static var service: SMAppService {
        SMAppService.daemon(plistName: servicePlist)
    }

    static var status: PrivilegedHelperStatus {
        switch service.status {
        case .notRegistered: return .notRegistered
        case .requiresApproval: return .approvalRequired
        case .enabled: return .enabled
        case .notFound: return .notRegistered
        @unknown default: return .unavailable
        }
    }

    static func register() throws {
        try service.register()
    }

    /// Unregister then register so SMAppService picks up a new helper CDHash after an
    /// upgrade or local ad-hoc rebuild. May move status to `.requiresApproval`.
    static func reregister() throws {
        let svc = service
        switch svc.status {
        case .enabled, .requiresApproval:
            do {
                try svc.unregister()
                AppLog.info("Privileged helper unregistered in order to refresh CDHash.")
            } catch {
                AppLog.warning("Privileged helper unregister before re-register: \(error.localizedDescription)")
            }
            // Give smd a moment to drop the old submission (cdhash / parent version).
            Thread.sleep(forTimeInterval: 0.8)
        default:
            break
        }
        try svc.register()
        AppLog.info("Privileged helper registered (status=\(String(describing: svc.status))).")
    }

    static var installationProblem: String? {
        let bundleURL = Bundle.main.bundleURL.standardizedFileURL.resolvingSymlinksInPath()
        guard bundleURL.deletingLastPathComponent().path == "/Applications" else {
            return L10n.t("privileged_helper_install_location")
        }
        let protectedPaths = [
            bundleURL.path,
            bundleURL.appendingPathComponent("Contents/MacOS/ProxyManagerApp").path,
            bundleURL.appendingPathComponent("Contents/Library/LaunchServices/ProxyManagerPrivilegedHelper").path
        ]
        for path in protectedPaths where !isRootProtected(path: path) {
            return L10n.t("privileged_helper_install_location")
        }
        return nil
    }

    private static func isRootProtected(path: String) -> Bool {
        let resolvedPath = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        var current = URL(fileURLWithPath: "/")
        for component in resolvedPath.pathComponents.dropFirst() {
            current.appendPathComponent(component)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: current.path),
                  let owner = attributes[.ownerAccountID] as? NSNumber,
                  owner.intValue == 0,
                  let permissions = attributes[.posixPermissions] as? NSNumber,
                  (permissions.intValue & (current.path == "/Applications" ? 0o002 : 0o022)) == 0
            else {
                return false
            }
        }
        return true
    }

    @MainActor
    static func openApprovalSettings() {
        WindowFocus.prepareForSystemSettings()
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Runs privileged networksetup commands. On timeout / XPC failure after an upgrade,
    /// refreshes SMAppService registration once so the new helper CDHash is accepted.
    static func execute(_ commands: [[String]]) -> String? {
        switch status {
        case .enabled:
            break
        case .approvalRequired:
            return L10n.t("privileged_helper_approval_required")
        case .notRegistered:
            return L10n.t("privileged_helper_not_installed")
        case .unavailable:
            return L10n.t("privileged_helper_unavailable")
        }

        if let error = executeWithRetries(commands) {
            // SMAppService can still report `.enabled` while the helper repeatedly exits
            // with EX_CONFIG (78) because LWCR still pins the previous build's CDHash
            // (common after ad-hoc rebuilds and some in-place upgrades). Refresh registration once.
            if isTransientCommunicationError(error) {
                AppLog.warning(
                    "Privileged helper unreachable while status=enabled; refreshing SMAppService registration. (\(error))"
                )
                do {
                    try reregister()
                } catch {
                    AppLog.error("Privileged helper re-register failed: \(error.localizedDescription)")
                    return "\(L10n.t("privileged_helper_registration_failed"))\n\(error.localizedDescription)"
                }
                switch status {
                case .approvalRequired:
                    return L10n.t("privileged_helper_approval_required")
                case .enabled:
                    if let retryError = executeWithRetries(commands) {
                        return retryError
                    }
                    return nil
                case .notRegistered:
                    return L10n.t("privileged_helper_not_installed")
                case .unavailable:
                    return L10n.t("privileged_helper_unavailable")
                }
            }
            return error
        }
        return nil
    }

    private static func executeWithRetries(_ commands: [[String]]) -> String? {
        let maxAttempts = 3
        var lastError: String?
        for attempt in 1...maxAttempts {
            let timeoutSeconds: TimeInterval = attempt == 1 ? 5 : (attempt == 2 ? 8 : 12)
            let error = executeOnce(commands, timeoutSeconds: timeoutSeconds)
            if error == nil { return nil }
            lastError = error
            if !isTransientCommunicationError(error) { return error }
            if attempt < maxAttempts {
                AppLog.warning(
                    "Privileged helper communication failed (attempt \(attempt)/\(maxAttempts)): \(error ?? ""). Retrying…"
                )
                Thread.sleep(forTimeInterval: 0.4 * Double(attempt))
            }
        }
        return lastError
    }

    private static func isTransientCommunicationError(_ message: String?) -> Bool {
        guard let message, !message.isEmpty else { return false }
        let lower = message.lowercased()
        let markers = [
            "couldn't communicate with a helper application",
            "could not communicate with a helper application",
            "couldn't communicate with a helper application",
            "the connection was invalidated",
            "connection interrupted",
            "could not connect to the privileged helper",
            "the privileged helper did not respond",
            "error code=4097",
            "error code=4099",
            "nscode=4097",
            "nscode=4099",
        ]
        return markers.contains { lower.contains($0) }
    }

    private static func executeOnce(_ commands: [[String]], timeoutSeconds: TimeInterval) -> String? {
        do {
            let request = try JSONEncoder().encode(commands.map(PrivilegedHelperCommand.init(arguments:)))
            let connection = NSXPCConnection(
                machServiceName: PrivilegedHelperConfiguration.serviceIdentifier,
                options: .privileged
            )
            connection.setCodeSigningRequirement(
                "identifier \"\(PrivilegedHelperConfiguration.serviceIdentifier)\""
            )
            connection.remoteObjectInterface = NSXPCInterface(with: PrivilegedHelperProtocol.self)

            let reply = HelperReply()
            connection.invalidationHandler = {
                reply.finish(error: "The privileged helper connection was invalidated.")
            }
            connection.interruptionHandler = {
                reply.finish(error: "The privileged helper connection was interrupted.")
            }
            connection.resume()
            defer { connection.invalidate() }

            let proxy = connection.remoteObjectProxyWithErrorHandler { error in
                reply.finish(error: error.localizedDescription)
            } as? PrivilegedHelperProtocol
            guard let proxy else { return "Could not connect to the privileged helper." }
            proxy.execute(request) { data in
                do {
                    let response = try JSONDecoder().decode(PrivilegedHelperResponse.self, from: data)
                    reply.finish(error: response.error)
                } catch {
                    reply.finish(error: error.localizedDescription)
                }
            }

            guard reply.wait(timeout: .now() + timeoutSeconds) else {
                AppLog.error(
                    "Privileged helper XPC timed out after \(Int(timeoutSeconds))s "
                    + "(SMAppService may still pin an old CDHash — re-register the helper)."
                )
                return "The privileged helper did not respond before the request timed out."
            }
            return reply.error
        } catch {
            return error.localizedDescription
        }
    }
}

private final class HelperReply {
    private let lock = NSLock()
    private let semaphore = DispatchSemaphore(value: 0)
    private var hasFinished = false
    private var storedError: String?

    var error: String? {
        lock.lock()
        defer { lock.unlock() }
        return storedError
    }

    func finish(error: String?) {
        lock.lock()
        defer { lock.unlock() }
        guard !hasFinished else { return }
        hasFinished = true
        storedError = error
        semaphore.signal()
    }

    func wait(timeout: DispatchTime) -> Bool {
        semaphore.wait(timeout: timeout) == .success
    }
}
