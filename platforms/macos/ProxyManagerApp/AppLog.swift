import Foundation

/// Log severity. Higher numeric value = more severe / less verbose.
enum LogLevel: String, CaseIterable, Comparable {
    case debug = "DEBUG"
    case info  = "INFO"
    case warn  = "WARN"
    case error = "ERROR"
    case off   = "OFF"

    var rank: Int {
        switch self {
        case .debug: return 0
        case .info:  return 1
        case .warn:  return 2
        case .error: return 3
        case .off:   return 4
        }
    }

    static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
        lhs.rank < rhs.rank
    }

    static func from(_ raw: String?) -> LogLevel {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !raw.isEmpty else {
            return .info
        }
        return LogLevel(rawValue: raw) ?? {
            // Accept common aliases
            switch raw {
            case "WARNING": return .warn
            case "TRACE":   return .debug
            default:        return .info
            }
        }()
    }

    /// User-facing label (localized via L10n).
    var displayName: String {
        switch self {
        case .debug: return L10n.t("log_level_debug")
        case .info:  return L10n.t("log_level_info")
        case .warn:  return L10n.t("log_level_warn")
        case .error: return L10n.t("log_level_error")
        case .off:   return L10n.t("log_level_off")
        }
    }
}

/// Thread-safe file + unified-log writer with level filtering and rotation.
enum AppLog {
    static let logFileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs", isDirectory: true)
        .appendingPathComponent("ProxyManagerApp.log")

    private static let lock = NSLock()
    private static let dateFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // Use system local timezone (not UTC) so log timestamps match the host clock.
        f.timeZone = TimeZone.current
        return f
    }()
    private static let maxBytes: UInt64 = 5 * 1024 * 1024
    private static let archiveCount = 3

    /// Minimum level that will be written. Defaults to `.info`.
    private static var minLevel: LogLevel = .info

    /// Apply a new minimum level (hot). Called from Settings and at launch.
    static func setMinLevel(_ level: LogLevel) {
        lock.lock()
        minLevel = level
        lock.unlock()
        // Always record the change itself at INFO so operators can see the switch.
        if level != .off {
            write(.info, "Log level set to \(level.rawValue)")
        }
    }

    static func currentMinLevel() -> LogLevel {
        lock.lock()
        defer { lock.unlock() }
        return minLevel
    }

    // MARK: - Public API

    static func debug(_ message: String) {
        write(.debug, message)
    }

    static func info(_ message: String) {
        write(.info, message)
    }

    static func warning(_ message: String) {
        write(.warn, message)
    }

    static func error(_ message: String, error: Error? = nil) {
        let text = error.map { "\(message): \($0.localizedDescription)" } ?? message
        write(.error, text)
    }

    // MARK: - Core

    private static func write(_ level: LogLevel, _ message: String) {
        lock.lock()
        defer { lock.unlock() }

        guard level.rank >= minLevel.rank, minLevel != .off else { return }

        let line = "\(dateFormatter.string(from: Date())) [\(level.rawValue)] \(message)\n"
        // Mirror to unified logging so Console.app still shows messages.
        NSLog("%@", line.trimmingCharacters(in: .newlines))

        do {
            let fileManager = FileManager.default
            let directory = logFileURL.deletingLastPathComponent()
            try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)

            do {
                try rotateIfNeeded(fileManager, incomingBytes: UInt64(line.utf8.count))
            } catch {
                NSLog("ProxyManagerApp: log rotation failed: %@", error.localizedDescription)
            }

            if !fileManager.fileExists(atPath: logFileURL.path),
               !fileManager.createFile(atPath: logFileURL.path, contents: nil) {
                throw CocoaError(.fileWriteUnknown)
            }

            let handle = try FileHandle(forWritingTo: logFileURL)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch {
            NSLog("ProxyManagerApp: could not write log file: %@", error.localizedDescription)
        }
    }

    private static func rotateIfNeeded(_ fileManager: FileManager, incomingBytes: UInt64) throws {
        guard fileManager.fileExists(atPath: logFileURL.path),
              let attributes = try? fileManager.attributesOfItem(atPath: logFileURL.path),
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              size + incomingBytes > maxBytes else {
            return
        }

        for index in stride(from: archiveCount, through: 1, by: -1) {
            let src = logFileURL.deletingPathExtension().appendingPathExtension("log.\(index)")
            let dst = logFileURL.deletingPathExtension().appendingPathExtension("log.\(index + 1)")
            if index == archiveCount {
                try? fileManager.removeItem(at: dst)
            }
            if fileManager.fileExists(atPath: src.path) {
                try? fileManager.removeItem(at: dst)
                try fileManager.moveItem(at: src, to: dst)
            }
        }
        let firstArchive = logFileURL.deletingPathExtension().appendingPathExtension("log.1")
        try? fileManager.removeItem(at: firstArchive)
        try fileManager.moveItem(at: logFileURL, to: firstArchive)
    }
}
