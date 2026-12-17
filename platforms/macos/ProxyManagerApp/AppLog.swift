import Foundation

enum AppLog {
    static let logFileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs", isDirectory: true)
        .appendingPathComponent("ProxyManagerApp.log")

    private static let lock = NSLock()
    private static let dateFormatter = ISO8601DateFormatter()
    private static let maxBytes: UInt64 = 5 * 1024 * 1024
    private static let archiveCount = 3

    static func info(_ message: String) {
        write("INFO", message)
    }

    static func warning(_ message: String) {
        write("WARN", message)
    }

    static func error(_ message: String, error: Error? = nil) {
        write("ERROR", error.map { "\(message): \($0.localizedDescription)" } ?? message)
    }

    private static func write(_ level: String, _ message: String) {
        lock.lock()
        defer { lock.unlock() }

        let line = "\(dateFormatter.string(from: Date())) [\(level)] \(message)\n"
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
            let source = index == 1 ? logFileURL : archiveURL(index - 1)
            let destination = archiveURL(index)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            if fileManager.fileExists(atPath: source.path) {
                try fileManager.moveItem(at: source, to: destination)
            }
        }
    }

    private static func archiveURL(_ index: Int) -> URL {
        URL(fileURLWithPath: "\(logFileURL.path).\(index)")
    }
}
