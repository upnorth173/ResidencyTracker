import Foundation
import SwiftData

nonisolated struct ResidencyDataExport: Codable, Sendable {
    var logs: [ResidencyLogDTO]
    /// Optional so backups made before evidence existed still decode.
    var evidence: [EvidenceDTO]?
}

nonisolated struct EvidenceDTO: Codable, Sendable {
    var id: String
    var dayKey: String
    var title: String
    var note: String?
    var fileName: String?
    var contentType: String?
    var data: Data?
    var createdAt: Date?
    /// Automatic backups store each item's data once, in the Evidence folder beside them, and name the file here.
    var dataFile: String?
}

extension EvidenceDTO {
    /// Pass `includingData: false` to avoid loading the attachment from storage.
    init(_ evidence: Evidence, includingData: Bool = true) {
        self.init(
            id: evidence.id ?? UUID().uuidString,
            dayKey: evidence.dayKey ?? "",
            title: evidence.title ?? "Evidence",
            note: evidence.note,
            fileName: evidence.fileName,
            contentType: evidence.contentType,
            data: includingData ? evidence.data : nil,
            createdAt: evidence.createdAt
        )
    }
}

nonisolated struct ResidencyLogDTO: Codable, Sendable {
    var date: Date
    var locationName: String
    var latitude: Double
    var longitude: Double
    var isPending: Bool
    var status: String
    // Optional so backups made before these fields existed still decode.
    var dayKey: String?
    var source: String?
    var createdAt: Date?
    var modifiedAt: Date?
    var originalLocationName: String?
    var timeZoneIdentifier: String?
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
            dayKey: log.effectiveDayKey,
            source: log.source,
            createdAt: log.createdAt,
            modifiedAt: log.modifiedAt,
            originalLocationName: log.originalLocationName,
            timeZoneIdentifier: log.timeZoneIdentifier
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

/// A saved automatic backup.
struct AutoBackupFile: Hashable {
    let url: URL
    let date: Date
    let entryCount: Int
}

class BackupManager {
    static let shared = BackupManager()

    /// How many daily automatic backups to keep (the largest one is always kept as well).
    static let retainedBackupCount = 14

    private static let autoBackupPrefix = "AutoBackup-"
    /// Folder beside the automatic backups holding one copy of each evidence attachment.
    private static let evidenceFolderName = "Evidence"

    /// Documents/Backups, visible in the Files app under On My iPhone › ResidencyTracker.
    nonisolated static var defaultBackupDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Backups", isDirectory: true)
    }

    /// Writes today's automatic backup, keeping a rolling set of daily copies.
    /// Older copies are pruned, but the backup with the most entries is never deleted, so a sync
    /// problem that empties the store can't rotate the last good copy away.
    @discardableResult
    func performAutoBackup(records: [ResidencyTracker], evidence: [Evidence] = [], directory: URL = BackupManager.defaultBackupDirectory, now: Date = Date()) async -> URL? {
        guard !records.isEmpty else {
            FileLogger.shared.log("Backup: Skipped auto backup because there are no entries.")
            return nil
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let previousLargest = autoBackups(in: directory).map(\.entryCount).max() ?? 0
        if records.count < previousLargest / 2 {
            FileLogger.shared.log("Backup: Entry count dropped from \(previousLargest) to \(records.count). Older backups are kept.")
        }

        // The entry count is part of the name so pruning never needs to read a file, which
        // isn't possible while the phone is locked (see the file protection below).
        let day = DayKey.make(for: now)
        let url = directory.appendingPathComponent("\(Self.autoBackupPrefix)\(day)-n\(records.count).json")
        // Background tasks may run while the phone is locked: this protection lets new files be
        // written then, but they can only be read once the phone has been unlocked.
        let evidenceDTOs = await saveEvidenceFiles(evidence, in: directory, now: now)
        let export = ResidencyDataExport(logs: records.map(ResidencyLogDTO.init), evidence: evidenceDTOs.isEmpty ? nil : evidenceDTOs)
        guard await write(export, to: url, protection: .completeFileProtectionUnlessOpen) else { return nil }
        for backup in autoBackups(in: directory) where DayKey.make(for: backup.date) == day && backup.url != url {
            try? FileManager.default.removeItem(at: backup.url)
        }
        FileLogger.shared.log("Backup: Auto backup saved (\(records.count) entries).")
        pruneAutoBackups(in: directory)
        pruneEvidenceFiles(in: directory, keeping: Set(evidenceDTOs.compactMap(\.dataFile)))
        return url
    }

    /// Writes each attachment to the evidence folder unless it's already there (evidence is only ever
    /// added or deleted, never edited), and returns DTOs that name those files instead of embedding the
    /// data, so daily backups don't each carry a copy of every photo.
    private func saveEvidenceFiles(_ evidence: [Evidence], in directory: URL, now: Date) async -> [EvidenceDTO] {
        let folder = directory.appendingPathComponent(Self.evidenceFolderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var dtos: [EvidenceDTO] = []
        var newFiles: [(index: Int, url: URL, data: Data)] = []
        for item in evidence {
            var dto = EvidenceDTO(item, includingData: false)
            let fileName = dto.id.replacingOccurrences(of: "/", with: "_")
            let fileURL = folder.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: fileURL.path) {
                dto.dataFile = fileName
                // Marks the file as still referenced (see pruneEvidenceFiles).
                try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: fileURL.path)
            } else if let data = item.data {
                dto.dataFile = fileName
                newFiles.append((dtos.count, fileURL, data))
            }
            dtos.append(dto)
        }

        let failed = await Task.detached(priority: .utility) {
            newFiles.filter { file in
                do {
                    try file.data.write(to: file.url, options: [.atomic, .completeFileProtectionUnlessOpen])
                    try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: file.url.path)
                    return false
                } catch {
                    FileLogger.shared.log("Backup: Evidence write failed: \(error.localizedDescription)")
                    return true
                }
            }
        }.value
        // Anything that couldn't be written separately is embedded instead, so the backup is still complete.
        for file in failed {
            dtos[file.index].dataFile = nil
            dtos[file.index].data = file.data
        }
        return dtos
    }

    /// Deletes attachments for evidence that's no longer in the store, once no kept backup can refer to them.
    /// Every backup refreshes the modification date of the files it names, so a file last touched before
    /// the oldest kept backup is no longer referenced by any of them.
    private func pruneEvidenceFiles(in directory: URL, keeping current: Set<String>) {
        guard let oldest = autoBackups(in: directory).map(\.date).min() else { return }
        let folder = directory.appendingPathComponent(Self.evidenceFolderName, isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files where !current.contains(file.lastPathComponent) {
            guard let modified = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  modified < oldest else { continue }
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Automatic backups in the directory, newest first.
    func autoBackups(in directory: URL = BackupManager.defaultBackupDirectory) -> [AutoBackupFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return urls
            .filter { $0.lastPathComponent.hasPrefix(Self.autoBackupPrefix) && $0.pathExtension == "json" }
            .compactMap { url in
                // "AutoBackup-2024-05-01-n123.json"; older backups have no "-n123" and are read instead.
                let name = url.deletingPathExtension().lastPathComponent.dropFirst(Self.autoBackupPrefix.count)
                let dayKey = String(name.prefix(10))
                guard let date = ResidencyStats.date(forDayKey: dayKey) else { return nil }
                let countText = name.dropFirst(10)
                let count = countText.hasPrefix("-n") ? Int(countText.dropFirst(2)) : nil
                return AutoBackupFile(url: url, date: date, entryCount: count ?? entryCount(at: url))
            }
            .sorted { $0.date > $1.date }
    }

    private func pruneAutoBackups(in directory: URL) {
        let backups = autoBackups(in: directory)
        let largest = backups.max { $0.entryCount < $1.entryCount }
        for backup in backups.dropFirst(Self.retainedBackupCount) where backup != largest {
            try? FileManager.default.removeItem(at: backup.url)
        }
    }

    private func entryCount(at url: URL) -> Int {
        guard let data = try? Data(contentsOf: url), let export = try? Self.decoder.decode(ResidencyDataExport.self, from: data) else { return 0 }
        return export.logs.count
    }

    /// Exports all records to a temporary JSON file for sharing.
    func exportData(records: [ResidencyTracker], evidence: [Evidence] = []) async -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("ResidencyBackup.json")
        // A shared export is a single file, so attachments are embedded rather than stored beside it.
        let export = ResidencyDataExport(logs: records.map(ResidencyLogDTO.init), evidence: evidence.isEmpty ? nil : evidence.map { EvidenceDTO($0) })
        // Exports are made in the foreground, so they can use the strictest protection.
        return await write(export, to: url, protection: .completeFileProtection) ? url : nil
    }

    /// Encodes and writes the export in the background. Build it on the main actor first,
    /// since SwiftData models aren't thread-safe.
    private func write(_ export: ResidencyDataExport, to url: URL, protection: Data.WritingOptions) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            do {
                try encoder.encode(export).write(to: url, options: [.atomic, protection])
                return true
            } catch {
                FileLogger.shared.log("Backup: Write failed: \(error.localizedDescription)")
                return false
            }
        }.value
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// Merges a backup into the store. Existing entries are kept; backup entries are added
    /// unless the same day and location is already recorded. Returns the number of entries added.
    @discardableResult
    func restore(from url: URL, persister: DataPersister) throws -> Int {
        guard let data = try? Data(contentsOf: url) else { throw BackupError.unreadable }
        guard let decoded = try? Self.decoder.decode(ResidencyDataExport.self, from: data) else { throw BackupError.invalidFormat }

        FileLogger.shared.log("Backup: Restoring \(decoded.logs.count) entries.")
        let inserted = decoded.logs.filter { persister.restoreEntry($0) }.count
        // Automatic backups name attachment files in the evidence folder beside them rather than embedding the data.
        let evidenceFolder = url.deletingLastPathComponent().appendingPathComponent(Self.evidenceFolderName, isDirectory: true)
        let evidenceAdded = (decoded.evidence ?? []).filter { dto in
            var dto = dto
            if dto.data == nil, let file = dto.dataFile {
                dto.data = try? Data(contentsOf: evidenceFolder.appendingPathComponent(file))
            }
            return persister.restoreEvidence(dto)
        }.count
        FileLogger.shared.log("Backup: Restore complete. Added \(inserted) entries and \(evidenceAdded) evidence items.")
        return inserted
    }
}
