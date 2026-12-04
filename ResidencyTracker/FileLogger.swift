import Foundation

/// Thread-safe append-only diagnostic log stored in Application Support.
/// The file is rotated once it exceeds `maxFileSize` so it can't grow without bound.
nonisolated final class FileLogger: @unchecked Sendable {
    static let shared = FileLogger()

    private let fileURL: URL
    private let archiveURL: URL
    private let queue = DispatchQueue(label: "com.residencytracker.filelogger")
    private let maxFileSize = 1_000_000

    private init() {
        let directory = FileManager.default.applicationSupportDirectoryCreatingIfNeeded
        self.fileURL = directory.appendingPathComponent("logs.txt")
        self.archiveURL = directory.appendingPathComponent("logs.previous.txt")
    }

    func log(_ message: String) {
        let timestamp = Date().formatted(date: .numeric, time: .standard)
        let entry = "\(timestamp): \(message)\n"
        #if DEBUG
        print(entry, terminator: "")
        #endif

        queue.async { [fileURL, archiveURL, maxFileSize] in
            guard let data = entry.data(using: .utf8) else { return }
            let fileManager = FileManager.default

            if let size = (try? fileManager.attributesOfItem(atPath: fileURL.path))?[.size] as? Int, size > maxFileSize {
                try? fileManager.removeItem(at: archiveURL)
                try? fileManager.moveItem(at: fileURL, to: archiveURL)
            }

            if let handle = try? FileHandle(forWritingTo: fileURL) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: fileURL, options: .atomic)
            }
        }
    }

    /// Most recent log lines, newest first.
    func getRecentLogs(limit: Int = 200) -> [String] {
        queue.sync {
            guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
            let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
            return Array(lines.suffix(limit).reversed())
        }
    }

    func getLogFileURL() -> URL {
        fileURL
    }
}

extension FileManager {
    /// Application Support isn't created automatically on iOS; writes into it fail until it exists.
    nonisolated var applicationSupportDirectoryCreatingIfNeeded: URL {
        let url = urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Makes a foreground-created export (PDF, CSV) unreadable while the phone is locked.
    nonisolated func protectCompletely(_ url: URL) {
        try? setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
    }
}

extension Double {
    /// Coordinates rounded to ~1 km for logging, so the log file doesn't hold precise locations.
    nonisolated var coarseCoordinate: String {
        String(format: "%.2f", self)
    }
}
