import Foundation
import Network

/// Lightweight pre-health checks: TCP for manual endpoints, short HTTP fetch for PAC URLs.
/// Does not change system proxy settings.
enum ProxyReachability {
    enum Result: Equatable {
        case reachable
        case unreachable(String)
        case skipped(String)

        var isOK: Bool {
            if case .reachable = self { return true }
            if case .skipped = self { return true }
            return false
        }

        var detail: String {
            switch self {
            case .reachable: return ""
            case .unreachable(let m), .skipped(let m): return m
            }
        }
    }

    /// Manual: TCP connect to host:port. PAC: fetch a few bytes from the PAC URL.
    static func check(profile: ProxyProfile, timeoutSeconds: TimeInterval = 3) async -> Result {
        switch profile.kind {
        case .manual:
            return await tcp(endpoint: profile.endpoint, timeoutSeconds: timeoutSeconds)
        case .pac:
            return await pacURL(profile.endpoint, timeoutSeconds: timeoutSeconds)
        }
    }

    static func tcp(endpoint: String, timeoutSeconds: TimeInterval) async -> Result {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProfileValidator.isHostPort(trimmed),
              let colon = trimmed.lastIndex(of: ":") else {
            return .skipped("invalid endpoint")
        }
        let host = String(trimmed[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        guard let port = NWEndpoint.Port(String(trimmed[trimmed.index(after: colon)...])) else {
            return .skipped("invalid port")
        }

        return await withCheckedContinuation { cont in
            let connection = NWConnection(
                host: NWEndpoint.Host(host),
                port: port,
                using: .tcp
            )
            let queue = DispatchQueue(label: "ProxyManagerApp.reachability")
            var settled = false
            let finish: (Result) -> Void = { result in
                guard !settled else { return }
                settled = true
                connection.cancel()
                cont.resume(returning: result)
            }

            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(.reachable)
                case .failed(let error):
                    finish(.unreachable(error.localizedDescription))
                case .cancelled:
                    break
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSeconds) {
                finish(.unreachable(L10n.t("reachability_timeout")))
            }
        }
    }

    static func pacURL(_ text: String, timeoutSeconds: TimeInterval) async -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            return .skipped("invalid PAC URL")
        }
        if scheme == "file" {
            let path = url.standardizedFileURL.path
            return FileManager.default.isReadableFile(atPath: path)
                ? .reachable
                : .unreachable(L10n.t("reachability_file_missing"))
        }
        guard ["http", "https"].contains(scheme), url.host?.isEmpty == false else {
            return .skipped("unsupported PAC URL")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = timeoutSeconds
        request.httpMethod = "GET"
        request.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
        do {
            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                if (200...399).contains(http.statusCode) {
                    return .reachable
                }
                return .unreachable(L10n.f("reachability_http", http.statusCode))
            }
            return .reachable
        } catch let error as URLError where error.code == .timedOut {
            return .unreachable(L10n.t("reachability_timeout"))
        } catch {
            return .unreachable(error.localizedDescription)
        }
    }
}
