import Foundation
import SwiftData

nonisolated struct ResidencyDataExport: Codable, Sendable {
    var logs: [ResidencyLogDTO]
}

nonisolated struct ResidencyLogDTO: Codable, Sendable {
    var date: Date
    var locationName: String
    var latitude: Double
    var longitude: Double
    var isPending: Bool
    var status: String
    /// Optional so backups made before day keys existed still decode.
    var dayKey: String?
}

extension ResidencyLogDTO {
    init(_ log: ResidencyTracker) {
        self.init(
            date: log.date ?? Date(),
            locationName: log.locationName ?? Constants.unknown,
            latitude: log.latitude ?? 0.0,
            longitude: log.longitude ?? 0.0,
            isPending: log.isPending ?? false,
            status: log.status ?? Constants.verified,
            dayKey: log.effectiveDayKey
        )
    }
}

enum BackupError: LocalizedError {
    case unreadable
    case invalidFormat

    var errorDescription: String? {
        switch self {
        case .unreadable: "The backup file couldn't be read."
        case .invalidFormat: "The file isn't a valid Residency Tracker backup."
        }
    }
}

class BackupManager {
    static let shared = BackupManager()

    /// Writes a rolling backup to Application Support.
    func performAutoBackup(records: [ResidencyTracker]) async {
        let backupURL = FileManager.default.applicationSupportDirectoryCreatingIfNeeded.appendingPathComponent("AutoBackup.json")
        if await write(records: records, to: backupURL) {
            FileLogger.shared.log("Backup: Auto backup saved (\(records.count) entries).")
        }
    }

    /// Exports all records to a temporary JSON file for sharing.
    func exportData(records: [ResidencyTracker]) async -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ResidencyBackup.json")
        return await write(records: records, to: url) ? url : nil
    }

    /// Converts models to DTOs on the main actor (SwiftData models aren't thread-safe),
    /// then encodes and writes them in the background.
    private func write(records: [ResidencyTracker], to url: URL) async -> Bool {
        let export = ResidencyDataExport(logs: records.map(ResidencyLogDTO.init))
        return await Task.detached(priority: .userInitiated) {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try encoder.encode(export).write(to: url, options: .atomic)
                return true
            } catch {
                FileLogger.shared.log("Backup: Write failed: \(error.localizedDescription)")
                return false
            }
        }.value
    }

    /// Merges a backup into the store. Existing entries are kept; backup entries are added
    /// unless the same day and location is already recorded. Returns the number of entries added.
    @discardableResult
    func restore(from url: URL, persister: DataPersister) throws -> Int {
        guard let data = try? Data(contentsOf: url) else { throw BackupError.unreadable }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let decoded = try? decoder.decode(ResidencyDataExport.self, from: data) else { throw BackupError.invalidFormat }

        FileLogger.shared.log("Backup: Restoring \(decoded.logs.count) entries.")
        var inserted = 0
        for dto in decoded.logs {
            let added = persister.insertEntryIfUnique(
                date: dto.date,
                locationName: dto.locationName,
                latitude: dto.latitude,
                longitude: dto.longitude,
                isPending: dto.isPending,
                status: dto.status,
                dayKey: dto.dayKey
            )
            if added { inserted += 1 }
        }
        FileLogger.shared.log("Backup: Restore complete. Added \(inserted) entries.")
        return inserted
    }
}
