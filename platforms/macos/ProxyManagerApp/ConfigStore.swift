import Foundation

/// Windows-parity config safety for macOS:
/// atomic writes, rolling backups, schema version, quarantine, safe-mode.
enum ConfigStore {
    static let currentSchema = 1
    static let backupCount = 3
    static let maxStartupAttempts = 3

    private static let fm = FileManager.default

    // MARK: - Paths

    /// Prefer ProxyManagerApp; still reads legacy ProxySwitcher on first load.
    static var dataDirectory: URL {
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let modern = base.appendingPathComponent("ProxyManagerApp", isDirectory: true)
        let legacy = base.appendingPathComponent("ProxySwitcher", isDirectory: true)
        if !fm.fileExists(atPath: modern.path) {
            try? fm.createDirectory(at: modern, withIntermediateDirectories: true)
            // One-time copy of legacy files if modern is empty
            if fm.fileExists(atPath: legacy.path) {
                for name in ["config.json", "profiles.json", "state.json"] {
                    let src = legacy.appendingPathComponent(name)
                    let dst = modern.appendingPathComponent(name)
                    if fm.fileExists(atPath: src.path), !fm.fileExists(atPath: dst.path) {
                        try? fm.copyItem(at: src, to: dst)
                    }
                }
            }
        }
        return modern
    }

    static var configURL: URL { dataDirectory.appendingPathComponent("config.json") }
    static var profilesURL: URL { dataDirectory.appendingPathComponent("profiles.json") }
    static var stateURL: URL { dataDirectory.appendingPathComponent("state.json") }
    /// Bypass list (kept in its own file so existing config.json files stay decodable).
    static var bypassURL: URL { dataDirectory.appendingPathComponent("bypass.json") }
    static var corruptDirectory: URL {
        let d = dataDirectory.appendingPathComponent("corrupt", isDirectory: true)
        try? fm.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    // MARK: - State (safe mode)

    struct AppState: Codable {
        var schemaVersion: Int = 1
        var startupAttempts: Int = 0
        /// Original DNS servers per network service, recorded before this app first changed them.
        /// An empty list means "automatic". Optional so existing state.json files keep decoding.
        var dnsBackup: [String: [String]]? = nil
    }

    private(set) static var safeMode = false
    private(set) static var notices: [String] = []

    static func takeNotices() -> [String] {
        let n = notices
        notices = []
        return n
    }

    static func loadState() -> AppState {
        if let data = try? Data(contentsOf: stateURL),
           let s = try? JSONDecoder().decode(AppState.self, from: data) {
            if s.startupAttempts >= maxStartupAttempts {
                safeMode = true
                notices.append(L10n.t("config_safe_mode"))
                var reset = s
                reset.startupAttempts = 0
                saveState(reset)
                return reset
            }
            return s
        }
        return AppState()
    }

    static func saveState(_ state: AppState) {
        atomicWrite(encode(state), to: stateURL, backup: false)
    }

    static func beginStartup() {
        var s = loadState()
        s.startupAttempts += 1
        saveState(s)
    }

    static func markStartedCleanly() {
        var s = loadState()
        if s.startupAttempts == 0 { return }
        s.startupAttempts = 0
        saveState(s)
    }

    // MARK: - Atomic write + backups

    static func atomicWrite(_ data: Data, to url: URL, backup: Bool) {
        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if backup, fm.fileExists(atPath: url.path) {
                rotateBackups(for: url)
            }
            let tmp = url.appendingPathExtension("tmp-\(UUID().uuidString)")
            try data.write(to: tmp, options: .atomic)
            if fm.fileExists(atPath: url.path) {
                _ = try fm.replaceItemAt(url, withItemAt: tmp)
            } else {
                try fm.moveItem(at: tmp, to: url)
            }
        } catch {
            AppLog.error("Atomic write failed for \(url.lastPathComponent)", error: error)
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                AppLog.error("Fallback write failed for \(url.lastPathComponent)", error: error)
            }
        }
    }

    private static func rotateBackups(for url: URL) {
        // config.json.3 <- .2 <- .1 <- current
        for i in stride(from: backupCount, through: 2, by: -1) {
            let older = URL(fileURLWithPath: "\(url.path).\(i)")
            let newer = URL(fileURLWithPath: "\(url.path).\(i - 1)")
            if fm.fileExists(atPath: newer.path) {
                try? fm.removeItem(at: older)
                try? fm.moveItem(at: newer, to: older)
            }
        }
        let first = URL(fileURLWithPath: "\(url.path).1")
        try? fm.removeItem(at: first)
        try? fm.copyItem(at: url, to: first)
    }

    static func quarantine(_ url: URL, reason: String) {
        guard fm.fileExists(atPath: url.path) else { return }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let dest = corruptDirectory.appendingPathComponent("\(url.lastPathComponent).\(reason).\(stamp)")
        try? fm.moveItem(at: url, to: dest)
        notices.append(L10n.t("config_quarantined") + "\(url.lastPathComponent) → \(dest.lastPathComponent)")
    }

    // MARK: - Config envelope (schema)

    struct ConfigEnvelope<T: Codable>: Codable {
        var schemaVersion: Int
        var payload: T
    }

    static func loadPayload<T: Codable>(_ type: T.Type, from url: URL, legacyCandidates: [URL] = []) -> T? {
        if safeMode {
            // Prefer not to trust main file after crash loop
            if let restored = loadFromBackups(type, url: url) { return restored }
        }

        if let value = tryDecode(type, from: url) { return value }

        if fm.fileExists(atPath: url.path) {
            quarantine(url, reason: "corrupt")
        }

        if let restored = loadFromBackups(type, url: url) {
            notices.append(L10n.t("config_restored") + url.lastPathComponent)
            return restored
        }

        for legacy in legacyCandidates {
            if let value = tryDecode(type, from: legacy) {
                notices.append(L10n.t("config_imported") + url.lastPathComponent)
                return value
            }
        }
        return nil
    }

    private static func loadFromBackups<T: Codable>(_ type: T.Type, url: URL) -> T? {
        for i in 1...backupCount {
            let bak = URL(fileURLWithPath: "\(url.path).\(i)")
            if let value = tryDecode(type, from: bak) { return value }
        }
        return nil
    }

    private static func tryDecode<T: Codable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }

        // Prefer envelope { schemaVersion, payload }
        if let env = try? JSONDecoder().decode(ConfigEnvelope<T>.self, from: data) {
            if env.schemaVersion > currentSchema {
                notices.append(
                    "\(url.lastPathComponent)\(L10n.t("config_newer_schema"))\(env.schemaVersion)\(L10n.t("config_schema_loaded"))"
                )
            }
            return env.payload
        }

        // Plain payload (legacy ProxySwitcher files)
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func savePayload<T: Codable>(_ value: T, to url: URL) {
        let env = ConfigEnvelope(schemaVersion: currentSchema, payload: value)
        atomicWrite(encode(env), to: url, backup: true)
    }

    private static func encode<T: Encodable>(_ value: T) -> Data {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? enc.encode(value)) ?? Data("{}".utf8)
    }
}
