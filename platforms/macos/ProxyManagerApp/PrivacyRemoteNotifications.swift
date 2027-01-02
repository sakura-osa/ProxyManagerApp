import Foundation
import Darwin

/// Remote privacy-alert providers (Bark / Telegram) for macOS.
/// Delivery is asynchronous and never blocks privacy-check execution or the UI.
/// Secrets use the shared `KeychainHelper` (same service as the GitHub token).

struct PrivacyRemoteNotification {
    let checkType: String   // dns_leak | webrtc
    let result: String      // failed | error
    let completedAt: Date
    let summary: String
    let stableId: String
    let hostName: String
    let ipAddress: String

    var checkLabel: String {
        switch checkType {
        case "dns_leak": return L10n.t("privacy_dns_leak")
        case "webrtc": return L10n.t("privacy_webrtc")
        default: return checkType
        }
    }

    func formatMessage() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let time = formatter.string(from: completedAt)
        let resultLabel = result == "error" ? L10n.t("privacy_error") : L10n.t("privacy_failed")
        return L10n.f(
            result == "error" ? "privacy_notification_error_format" : "privacy_notification_abnormal_format",
            checkLabel,
            resultLabel,
            time,
            hostName,
            ipAddress
        )
    }
}

enum PrivacyRemoteNotificationResult {
    case success
    case failure(String, transient: Bool)
}

protocol PrivacyRemoteNotificationProvider {
    var name: String { get }
    var isConfigured: Bool { get }
    func send(_ notification: PrivacyRemoteNotification) async -> PrivacyRemoteNotificationResult
}

/// Async-safe dedup store (avoids NSLock in async contexts / Swift 6).
private actor DeliveredKeyStore {
    private var keys = Set<String>()

    func contains(_ key: String) -> Bool { keys.contains(key) }
    func insert(_ key: String) { keys.insert(key) }
}

enum PrivacyRemoteNotificationDispatcher {
    private static let sessionConfig: URLSessionConfiguration = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 20
        return config
    }()

    /// Default session with system TLS trust evaluation.
    private static let session = URLSession(configuration: sessionConfig)

    /// Optional session that accepts self-signed / private-CA certs (Bark self-host only).
    private static let insecureSession: URLSession = {
        let delegate = InsecureTLSDelegate()
        return URLSession(configuration: sessionConfig, delegate: delegate, delegateQueue: nil)
    }()

    private static let delivered = DeliveredKeyStore()

    // UserDefaults keys for non-secret settings
    private static let enabledKey = "remoteNotificationsEnabled"
    private static let barkEnabledKey = "barkNotificationsEnabled"
    private static let barkServerKey = "barkServerUrl"
    private static let barkInsecureTLSKey = "barkAllowInsecureTLS"
    private static let telegramEnabledKey = "telegramNotificationsEnabled"
    private static let telegramChatIdKey = "telegramChatId"

    // Keychain account keys (via shared KeychainHelper)
    private static let barkKeyAccount = "privacyBarkDeviceKey"
    private static let telegramTokenAccount = "privacyTelegramBotToken"

    static var remoteEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }
    static var barkEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: barkEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: barkEnabledKey) }
    }
    static var barkServerUrl: String {
        get { UserDefaults.standard.string(forKey: barkServerKey) ?? "https://api.day.app" }
        set { UserDefaults.standard.set(newValue, forKey: barkServerKey) }
    }
    /// When true, Bark HTTPS uses a session that accepts self-signed / private CA certificates.
    /// Only intended for self-hosted Bark; leave off for api.day.app.
    static var barkAllowInsecureTLS: Bool {
        get { UserDefaults.standard.bool(forKey: barkInsecureTLSKey) }
        set { UserDefaults.standard.set(newValue, forKey: barkInsecureTLSKey) }
    }
    static var telegramEnabled: Bool {
        get { UserDefaults.standard.bool(forKey: telegramEnabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: telegramEnabledKey) }
    }
    static var telegramChatId: String {
        get { UserDefaults.standard.string(forKey: telegramChatIdKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: telegramChatIdKey) }
    }

    static var barkDeviceKey: String {
        get { KeychainHelper.get(barkKeyAccount) ?? "" }
        set { KeychainHelper.set(newValue, forKey: barkKeyAccount) }
    }

    static var telegramBotToken: String {
        get { KeychainHelper.get(telegramTokenAccount) ?? "" }
        set { KeychainHelper.set(newValue, forKey: telegramTokenAccount) }
    }

    static func providers() -> [PrivacyRemoteNotificationProvider] {
        guard remoteEnabled else { return [] }
        var list: [PrivacyRemoteNotificationProvider] = []
        if barkEnabled {
            let barkSession = barkAllowInsecureTLS ? insecureSession : session
            list.append(BarkProvider(serverUrl: barkServerUrl, deviceKey: barkDeviceKey, session: barkSession))
        }
        if telegramEnabled {
            list.append(TelegramProvider(botToken: telegramBotToken, chatId: telegramChatId, session: session))
        }
        return list
    }

    /// Fire-and-forget after an abnormal result is recorded.
    static func notifyAbnormal(checkType: String, result: String, summary: String, stableId: String? = nil) {
        guard result == "failed" || result == "error" else { return }
        guard remoteEnabled else { return }
        let notification = PrivacyRemoteNotification(
            checkType: checkType,
            result: result,
            completedAt: Date(),
            summary: summary,
            stableId: stableId ?? "\(checkType)|\(result)|\(Int(Date().timeIntervalSince1970))",
            hostName: ProcessInfo.processInfo.hostName,
            ipAddress: currentIPAddresses()
        )
        Task.detached(priority: .utility) {
            await dispatch(notification, recordDelivery: true)
        }
    }

    /// Test path: does not touch Privacy History or permanent dedup state.
    static func testAll() async -> [(String, PrivacyRemoteNotificationResult)] {
        let notification = PrivacyRemoteNotification(
            checkType: "dns_leak",
            result: "failed",
            completedAt: Date(),
            summary: "Test notification",
            stableId: "test|\(UUID().uuidString)",
            hostName: ProcessInfo.processInfo.hostName,
            ipAddress: currentIPAddresses()
        )
        return await dispatch(notification, recordDelivery: false)
    }

    private static func currentIPAddresses() -> String {
        var interfaceList: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaceList) == 0, let firstInterface = interfaceList else {
            return L10n.t("privacy_notification_unknown")
        }
        defer { freeifaddrs(firstInterface) }

        var addresses = Set<String>()
        var currentInterface: UnsafeMutablePointer<ifaddrs>? = firstInterface
        while let interface = currentInterface?.pointee {
            currentInterface = interface.ifa_next
            let flags = Int32(interface.ifa_flags)
            guard flags & IFF_UP != 0,
                  flags & IFF_LOOPBACK == 0,
                  let socketAddress = interface.ifa_addr
            else { continue }

            var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
            let converted: UnsafePointer<CChar>?
            switch Int32(socketAddress.pointee.sa_family) {
            case AF_INET:
                var address = socketAddress.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                converted = inet_ntop(AF_INET, &address.sin_addr, &buffer, socklen_t(buffer.count))
            case AF_INET6:
                var address = socketAddress.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee }
                converted = inet_ntop(AF_INET6, &address.sin6_addr, &buffer, socklen_t(buffer.count))
            default:
                continue
            }

            guard converted != nil else { continue }
            let ipAddress = String(cString: buffer)
            if ipAddress.hasPrefix("127.") ||
                ipAddress.lowercased().hasPrefix("fe80:") ||
                ipAddress == "::1"
            {
                continue
            }
            addresses.insert(ipAddress)
        }

        return addresses.isEmpty
            ? L10n.t("privacy_notification_unknown")
            : addresses.sorted().joined(separator: ", ")
    }

    @discardableResult
    private static func dispatch(
        _ notification: PrivacyRemoteNotification,
        recordDelivery: Bool
    ) async -> [(String, PrivacyRemoteNotificationResult)] {
        var results: [(String, PrivacyRemoteNotificationResult)] = []
        for provider in providers() {
            let dedupKey = "\(provider.name)|\(notification.stableId)"
            if recordDelivery {
                if await delivered.contains(dedupKey) {
                    results.append((provider.name, .success))
                    continue
                }
            }
            guard provider.isConfigured else {
                results.append((provider.name, .failure("Provider is not configured.", transient: false)))
                continue
            }
            let result = await sendWithRetry(provider, notification)
            if recordDelivery, case .success = result {
                await delivered.insert(dedupKey)
            }
            results.append((provider.name, result))
            switch result {
            case .success:
                AppLog.info("Privacy remote notification delivered via \(provider.name).")
            case .failure(let msg, _):
                AppLog.warning("Privacy remote notification via \(provider.name) failed: \(msg)")
            }
        }
        return results
    }

    private static func sendWithRetry(
        _ provider: PrivacyRemoteNotificationProvider,
        _ notification: PrivacyRemoteNotification
    ) async -> PrivacyRemoteNotificationResult {
        let maxAttempts = 3
        for attempt in 1...maxAttempts {
            let result = await provider.send(notification)
            switch result {
            case .success:
                return result
            case .failure(_, let transient):
                if !transient || attempt == maxAttempts { return result }
                try? await Task.sleep(nanoseconds: UInt64(400_000_000 * attempt))
            }
        }
        return .failure("Exhausted retries.", transient: true)
    }
}

// MARK: - Providers

private struct BarkProvider: PrivacyRemoteNotificationProvider {
    let serverUrl: String
    let deviceKey: String
    let session: URLSession
    var name: String { "Bark" }
    var isConfigured: Bool {
        let base = serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = deviceKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, !key.isEmpty, let url = URL(string: base),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
        else { return false }
        return true
    }

    func send(_ notification: PrivacyRemoteNotification) async -> PrivacyRemoteNotificationResult {
        let key = deviceKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let attempts = Self.endpointAttempts(serverUrl: serverUrl, deviceKey: key)
        guard !attempts.isEmpty else {
            return .failure("Invalid Bark URL.", transient: false)
        }

        var lastFailure: PrivacyRemoteNotificationResult = .failure("Bark request failed.", transient: true)
        for endpoint in attempts {
            var payload: [String: String] = [
                "title": "ProxyManagerApp Privacy Alert",
                "body": notification.formatMessage(),
                "group": "ProxyManagerApp",
            ]
            if endpoint.includeKeyInBody {
                payload["device_key"] = key
            }
            guard let json = try? JSONSerialization.data(withJSONObject: payload) else {
                return .failure("Failed to encode Bark payload.", transient: false)
            }
            var request = URLRequest(url: endpoint.url)
            request.httpMethod = "POST"
            request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = json
            do {
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse else {
                    lastFailure = .failure("Invalid response.", transient: true)
                    continue
                }
                if (200..<300).contains(http.statusCode) { return .success }
                // 404 on path-style → try next endpoint (/push)
                let body = String(data: data, encoding: .utf8) ?? ""
                let snippet = body.count > 120 ? String(body.prefix(120)) + "…" : body
                let transient = http.statusCode >= 500 || http.statusCode == 408 || http.statusCode == 429
                lastFailure = .failure("HTTP \(http.statusCode): \(snippet)", transient: transient)
                if http.statusCode == 404 || http.statusCode == 405 {
                    continue
                }
                // Non-retryable HTTP (auth/validation) — stop
                if !transient { return lastFailure }
            } catch {
                let ns = error as NSError
                if ns.domain == NSURLErrorDomain &&
                    (ns.code == NSURLErrorServerCertificateUntrusted
                     || ns.code == NSURLErrorServerCertificateHasBadDate
                     || ns.code == NSURLErrorServerCertificateHasUnknownRoot
                     || ns.code == NSURLErrorSecureConnectionFailed
                     || ns.code == NSURLErrorClientCertificateRejected
                     || ns.code == NSURLErrorClientCertificateRequired) {
                    return .failure(
                        "TLS failed for this Bark server. If it is self-hosted with a self-signed certificate, enable “Allow insecure TLS”, or trust the certificate in Keychain. (\(error.localizedDescription))",
                        transient: false
                    )
                }
                lastFailure = .failure(error.localizedDescription, transient: true)
            }
        }
        return lastFailure
    }

    /// Build candidate endpoints: path-style `/{key}` first, then `/push` with device_key in body.
    private static func endpointAttempts(serverUrl: String, deviceKey: String) -> [(url: URL, includeKeyInBody: Bool)] {
        var raw = serverUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        while raw.hasSuffix("/") { raw.removeLast() }
        guard var components = URLComponents(string: raw),
              components.scheme != nil,
              components.host != nil
        else { return [] }

        // If the user pasted a full push URL that already ends with the device key, strip it.
        var pathParts = components.path.split(separator: "/").map(String.init)
        if let last = pathParts.last, last == deviceKey {
            pathParts.removeLast()
            components.path = pathParts.isEmpty ? "" : "/" + pathParts.joined(separator: "/")
        }

        let pathLower = components.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var results: [(URL, Bool)] = []

        if pathLower == "push" || pathLower.hasSuffix("/push") {
            // Only /push mode
            if let url = components.url {
                results.append((url, true))
            }
            return results
        }

        // 1) Path-style: {base}/{device_key}
        var pathStyle = components
        let basePath = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        pathStyle.path = basePath.isEmpty ? "/" + deviceKey : "/" + basePath + "/" + deviceKey
        if let url = pathStyle.url {
            results.append((url, false))
        }

        // 2) JSON /push: {base}/push with device_key in body
        var pushStyle = components
        pushStyle.path = basePath.isEmpty ? "/push" : "/" + basePath + "/push"
        if let url = pushStyle.url {
            results.append((url, true))
        }
        return results
    }
}

private struct TelegramProvider: PrivacyRemoteNotificationProvider {
    let botToken: String
    let chatId: String
    let session: URLSession
    var name: String { "Telegram" }
    var isConfigured: Bool {
        !botToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !chatId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func send(_ notification: PrivacyRemoteNotification) async -> PrivacyRemoteNotificationResult {
        let token = botToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let chat = chatId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: "https://api.telegram.org/bot\(token)/sendMessage") else {
            return .failure("Invalid Telegram URL.", transient: false)
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "chat_id=\(urlEncode(chat))",
            "text=\(urlEncode(notification.formatMessage()))",
            "disable_web_page_preview=true",
        ].joined(separator: "&")
        request.httpBody = body.data(using: .utf8)
        do {
            let (_, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return .failure("Invalid response.", transient: true)
            }
            if (200..<300).contains(http.statusCode) { return .success }
            let transient = http.statusCode >= 500 || http.statusCode == 408 || http.statusCode == 429
            return .failure("HTTP \(http.statusCode)", transient: transient)
        } catch {
            return .failure(error.localizedDescription, transient: true)
        }
    }
}

private func urlEncode(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&+=")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

// MARK: - Optional insecure TLS for self-hosted Bark

/// Accepts server trust challenges without evaluating the certificate chain.
/// Used only when the user enables "Allow insecure TLS" for Bark.
private final class InsecureTLSDelegate: NSObject, URLSessionDelegate {
    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }
}
