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
    private static let versionDefaultsKey = "PrivilegedHelperRegisteredAppVersion"
    private static let forceReregisterMarkerName = "helper-reregister-needed"

    private static var service: SMAppService {
        SMAppService.daemon(plistName: PrivilegedHelperConfiguration.servicePlistName)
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
        markCurrentVersionRegistered()
    }

    /// Unregister then register so SMAppService accepts the current helper CDHash.
    /// Required after most app upgrades when the helper binary changes.
    static func reregister() throws {
        let svc = service
        if svc.status == .enabled || svc.status == .requiresApproval {
            do {
                try svc.unregister()
                AppLog.info("Privileged helper unregistered before re-register.")
            } catch {
                AppLog.warning("Privileged helper unregister: \(error.localizedDescription)")
            }
            Thread.sleep(forTimeInterval: 1.2)
        }
        try svc.register()
        markCurrentVersionRegistered()
        AppLog.info("Privileged helper registered for app \(currentAppVersion).")
    }

    private static var currentAppVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private static func markCurrentVersionRegistered() {
        UserDefaults.standard.set(currentAppVersion, forKey: versionDefaultsKey)
        try? FileManager.default.removeItem(at: forceReregisterMarkerURL)
    }

    private static var forceReregisterMarkerURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("ProxyManagerApp", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(forceReregisterMarkerName)
    }

    /// Call once at launch after an in-app upgrade (or any version bump).
    /// Refreshes SMAppService when the app version changed or the installer left a marker.
    static func ensureRegisteredForCurrentVersion() {
        let marker = FileManager.default.fileExists(atPath: forceReregisterMarkerURL.path)
        let last = UserDefaults.standard.string(forKey: versionDefaultsKey)
        let versionChanged = last != currentAppVersion
        guard marker || versionChanged else { return }

        AppLog.info(
            "Privileged helper registration refresh "
            + "(marker=\(marker), lastVersion=\(last ?? "nil"), current=\(currentAppVersion))."
        )
        do {
            switch status {
            case .enabled, .requiresApproval:
                try reregister()
            case .notRegistered:
                try register()
            case .unavailable:
                AppLog.warning("Privileged helper unavailable; cannot refresh registration.")
            }
        } catch {
            AppLog.error("Privileged helper version refresh failed: \(error.localizedDescription)")
            // Leave version key unset / marker in place so the next launch retries,
            // and surface approval UI when the OS requires it.
            if status == .approvalRequired || error.localizedDescription.localizedCaseInsensitiveContains("not permitted") {
                DispatchQueue.main.async { openApprovalSettings() }
            }
        }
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
            // One repair attempt when SMAppService says enabled but XPC is dead
            // (typical after upgrade while still pinned to the previous CDHash).
            if isTransientCommunicationError(error) {
                AppLog.warning("Privileged helper XPC failed while enabled; attempting registration refresh.")
                do {
                    try reregister()
                } catch {
                    return "\(L10n.t("privileged_helper_registration_failed"))\n\(error.localizedDescription)"
                }
                if status == .approvalRequired {
                    return L10n.t("privileged_helper_approval_required")
                }
                if status == .enabled, let retry = executeWithRetries(commands) {
                    return retry
                }
                if status == .enabled { return nil }
            }
            return error
        }
        return nil
    }

    private static func executeWithRetries(_ commands: [[String]]) -> String? {
        let maxAttempts = 3
        var lastError: String?
        for attempt in 1...maxAttempts {
            let timeout: TimeInterval = attempt == 1 ? 6 : (attempt == 2 ? 10 : 15)
            let error = executeOnce(commands, timeoutSeconds: timeout)
            if error == nil { return nil }
            lastError = error
            if !isTransientCommunicationError(error) { return error }
            if attempt < maxAttempts {
                AppLog.warning("Privileged helper attempt \(attempt)/\(maxAttempts) failed: \(error ?? ""). Retrying…")
                Thread.sleep(forTimeInterval: 0.5 * Double(attempt))
            }
        }
        return lastError
    }

    private static func isTransientCommunicationError(_ message: String?) -> Bool {
        guard let message, !message.isEmpty else { return false }
        let lower = message.lowercased()
        return [
            "couldn't communicate with a helper application",
            "could not communicate with a helper application",
            "the connection was invalidated",
            "connection interrupted",
            "the privileged helper connection was interrupted",
            "could not connect to the privileged helper",
            "the privileged helper did not respond",
            "error code=4097",
            "error code=4099",
            "nscode=4097",
            "nscode=4099",
        ].contains { lower.contains($0) }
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
        lock.lock(); defer { lock.unlock() }
        return storedError
    }

    func finish(error: String?) {
        lock.lock(); defer { lock.unlock() }
        guard !hasFinished else { return }
        hasFinished = true
        storedError = error
        semaphore.signal()
    }

    func wait(timeout: DispatchTime) -> Bool {
        semaphore.wait(timeout: timeout) == .success
    }
}
