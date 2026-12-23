import Foundation
import CryptoKit
import Network

// Foundation-only helpers shared by the updater, the profile editor and the proxy manager.
// Release naming mirrors shared/release-contract.json and the Windows ReleaseAssets.cs;
// shared/scripts/check_release.py fails CI when the three drift apart.

enum AppBrand {
    static let name = "ProxyManagerApp"
}

enum ReleaseContract {
    static let defaultRepository = "sakura-osa/ProxyManagerApp"
    static let legacyRepository = "sakura-osa/ProxySwitcher"
    static let macAsset = "ProxyManagerApp-macos-universal.app.zip"
    static let legacyMacAsset = "ProxySwitcher.app.zip"
    static let checksumSuffix = ".sha256"
    static let bundleId = "com.sakura-osa.ProxyManagerApp"
    static let legacyBundleIds = ["com.example.ProxySwitcher"]
}

// MARK: - Version comparison

/// Semantic version with the same rules as the Windows SemVer.cs
/// (see shared/fixtures/semver-cases.json): optional "v" prefix, 1-4 numeric parts,
/// "-pre.release" identifiers (a pre-release sorts below its release), "+build" ignored.
struct SemVer: Comparable, CustomStringConvertible {
    let numbers: [Int]   // always 4 entries: major, minor, patch, revision
    let pre: [String]

    init?(_ text: String) {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }

        var core = s
        var preText = ""
        var hasPre = false
        if let dash = s.firstIndex(of: "-") {
            core = String(s[..<dash])
            preText = String(s[s.index(after: dash)...])
            hasPre = true
        }

        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(parts.count) else { return nil }
        var nums: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int(part) else { return nil }
            nums.append(n)
        }
        while nums.count < 4 { nums.append(0) }

        var ids: [String] = []
        if hasPre {
            let allowed = CharacterSet(charactersIn: "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ-")
            ids = preText.split(separator: ".", omittingEmptySubsequences: true).map(String.init)
            guard !ids.isEmpty, ids.allSatisfy({ $0.unicodeScalars.allSatisfy { allowed.contains($0) } }) else { return nil }
        }

        numbers = nums
        pre = ids
    }

    var description: String {
        let core = numbers[3] != 0
            ? "\(numbers[0]).\(numbers[1]).\(numbers[2]).\(numbers[3])"
            : "\(numbers[0]).\(numbers[1]).\(numbers[2])"
        return pre.isEmpty ? core : core + "-" + pre.joined(separator: ".")
    }

    static func == (a: SemVer, b: SemVer) -> Bool { compare(a, b) == 0 }
    static func < (a: SemVer, b: SemVer) -> Bool { compare(a, b) < 0 }

    /// -1, 0 or 1.
    static func compare(_ a: SemVer, _ b: SemVer) -> Int {
        for i in 0..<4 where a.numbers[i] != b.numbers[i] {
            return a.numbers[i] < b.numbers[i] ? -1 : 1
        }
        if a.pre.isEmpty && b.pre.isEmpty { return 0 }
        if a.pre.isEmpty { return 1 }
        if b.pre.isEmpty { return -1 }
        for i in 0..<min(a.pre.count, b.pre.count) {
            let c = comparePre(a.pre[i], b.pre[i])
            if c != 0 { return c }
        }
        if a.pre.count == b.pre.count { return 0 }
        return a.pre.count < b.pre.count ? -1 : 1
    }

    private static func isNumeric(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func comparePre(_ a: String, _ b: String) -> Int {
        let an = isNumeric(a), bn = isNumeric(b)
        if an && bn {
            // Compare by length first so very long numbers cannot overflow.
            let ta = String(a.drop(while: { $0 == "0" }))
            let tb = String(b.drop(while: { $0 == "0" }))
            if ta.count != tb.count { return ta.count < tb.count ? -1 : 1 }
            return ta == tb ? 0 : (ta < tb ? -1 : 1)
        }
        if an { return -1 }   // numeric identifiers sort below alphanumeric ones
        if bn { return 1 }
        return a == b ? 0 : (a < b ? -1 : 1)
    }
}

// MARK: - Release assets and checksums

enum ReleaseSupport {
    /// Finds the macOS package (current name first, then the legacy ProxySwitcher name)
    /// and its optional ".sha256" companion in a GitHub release "assets" array.
    /// Returns GitHub API asset URLs, which also work for private repositories.
    static func findMacAssets(in assets: [[String: Any]]) -> (zip: URL, checksum: URL?)? {
        func apiURL(named name: String) -> URL? {
            guard let asset = assets.first(where: {
                ($0["name"] as? String)?.caseInsensitiveCompare(name) == .orderedSame
            }), let raw = asset["url"] as? String else { return nil }
            return URL(string: raw)
        }
        for name in [ReleaseContract.macAsset, ReleaseContract.legacyMacAsset] {
            if let zip = apiURL(named: name) {
                return (zip, apiURL(named: name + ReleaseContract.checksumSuffix))
            }
        }
        return nil
    }

    /// First "app" bundle found directly inside an extracted release archive.
    static func findApp(in directory: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return items.first(where: { $0.pathExtension == "app" })
    }
}

enum ReleaseChecksum {
    /// Reads the first token of a "<sha256>  <name>" style file; nil when it is not 64 hex characters.
    static func parseExpected(_ text: String) -> String? {
        guard let token = text.split(whereSeparator: { $0.isWhitespace }).first else { return nil }
        let hash = token.lowercased()
        guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else { return nil }
        return hash
    }

    static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = handle.readData(ofLength: 1 << 20)
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Profile validation (same rules as the Windows ProfileValidator)

enum ProfileValidator {
    /// Returns a user-facing problem description, or nil when the profile is valid.
    static func validate(_ p: ProxyProfile) -> String? {
        validate(name: p.name, kind: p.kind, endpoint: p.endpoint, dnsServer: p.dnsServer)
    }

    static func validate(name: String, kind: ProxyProfile.Kind, endpoint: String, dnsServer: String) -> String? {
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return L10n.t("profile_validation_name_required") }

        let ep = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .pac:
            guard let url = URL(string: ep), let scheme = url.scheme?.lowercased() else {
                return L10n.t("profile_pac_invalid")
            }
            switch scheme {
            case "http", "https":
                if url.host?.isEmpty != false { return L10n.t("profile_pac_invalid") }
            case "file":
                // Local PAC only under Application Support/ProxyManagerApp (or legacy ProxySwitcher).
                let path = url.standardizedFileURL.path
                let ok = !path.contains("..") && (
                    path.contains("/Library/Application Support/ProxyManagerApp/")
                    || path.contains("/Library/Application Support/ProxySwitcher/")
                )
                if !ok { return L10n.t("profile_pac_invalid") }
            default:
                return L10n.t("profile_pac_invalid")
            }
        case .manual:
            if !isHostPort(ep) { return L10n.t("profile_validation_proxy_invalid") }
        }

        let dns = dnsServer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !dns.isEmpty && !isIPAddress(dns) { return L10n.t("profile_validation_dns_invalid") }
        return nil
    }

    /// "host:port", "1.2.3.4:8080" or "[::1]:8080" with a port in 1...65535.
    static func isHostPort(_ text: String) -> Bool {
        guard let colon = text.lastIndex(of: ":") else { return false }
        let host = String(text[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        let portText = String(text[text.index(after: colon)...])
        guard !host.isEmpty, let port = Int(portText), (1...65535).contains(port) else { return false }
        return isIPAddress(host) || isHostName(host)
    }

    static func dnsIPDefault(forManualProxy endpoint: String) -> String? {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isHostPort(trimmed), let colon = trimmed.lastIndex(of: ":") else { return nil }
        let host = String(trimmed[..<colon]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        return isIPAddress(host) ? host : nil
    }

    static func isIPAddress(_ text: String) -> Bool {
        IPv4Address(text) != nil || IPv6Address(text) != nil
    }

    private static func isHostName(_ text: String) -> Bool {
        guard text.count <= 253 else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._")
        return text.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}

// MARK: - PAC URL test (same checks as the Windows "Test PAC URL" button)

enum PacTester {
    enum Outcome {
        case needURL
        case ok
        case notPAC
        case http(Int)
        case timedOut
        case failed(String)

        var message: String {
            switch self {
            case .needURL: return L10n.t("profile_test_need_url")
            case .ok: return L10n.t("profile_test_ok")
            case .notPAC: return L10n.t("profile_test_not_pac")
            case .http(let status): return L10n.f("profile_test_http", status)
            case .timedOut: return L10n.f("profile_test_failed", L10n.t("profile_test_timeout"))
            case .failed(let reason): return L10n.f("profile_test_failed", reason)
            }
        }
    }

    /// Fetches the first 256 KB of an http(s) PAC URL and checks that it defines `FindProxyForURL`.
    static func test(_ text: String) async -> Outcome {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(),
              ["http", "https"].contains(scheme), url.host?.isEmpty == false else {
            return .needURL
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 8
        request.setValue("bytes=0-262143", forHTTPHeaderField: "Range")   // servers that ignore it just send everything
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                return .http(http.statusCode)
            }
            let sample = String(decoding: data.prefix(256 * 1024), as: UTF8.self)
            return sample.contains("FindProxyForURL") ? .ok : .notPAC
        } catch let error as URLError where error.code == .timedOut {
            return .timedOut
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
