import Foundation
import CoreLocation
import SQLite3

/// Entries saved by early versions of the app have a timestamp but no stored day or time zone.
/// Working their day out in the device's *current* time zone moves them when you travel: an entry
/// saved at midnight in Florida falls on the previous day once the phone is on Central time, where it
/// can look like a duplicate and be purged. These helpers give such entries a fixed day instead.
nonisolated enum LegacyDay {
    /// Best guess at the time zone an entry was recorded in: its US state's zone, else the zone of the
    /// nearest state when its coordinates are near one, else one estimated from its longitude, else the device's.
    static func timeZone(locationName: String?, latitude: Double?, longitude: Double?) -> TimeZone {
        if let name = locationName, let zone = USState.lookup(name)?.timeZone {
            return zone
        }
        guard let latitude, let longitude, !(latitude == 0 && longitude == 0) else { return .current }

        let location = CLLocation(latitude: latitude, longitude: longitude)
        let nearest = USState.all.min {
            location.distance(from: CLLocation(latitude: $0.latitude, longitude: $0.longitude))
                < location.distance(from: CLLocation(latitude: $1.latitude, longitude: $1.longitude))
        }
        if let nearest, let zone = nearest.timeZone,
           location.distance(from: CLLocation(latitude: nearest.latitude, longitude: nearest.longitude)) < 500_000 {
            return zone
        }
        // Solar time: no daylight saving, but within an hour or so of the local clock.
        return TimeZone(secondsFromGMT: Int((longitude / 15).rounded()) * 3600) ?? .current
    }

    /// The calendar day an entry recorded at `date` belongs to, in the time zone it was most likely recorded in.
    static func dayKey(date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return DayKey.make(for: date, calendar: calendar)
    }
}

/// Adds back entries from the store the app used before it moved into the shared App Group container
/// (needed by the widget). That older store is left untouched; entries are only copied out of it.
enum LegacyStoreRecovery {
    static let completedKey = "legacyStoreRecoveryCompleted"

    /// Where SwiftData kept the store before the app had an App Group.
    static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "default.store")
    }

    /// Copies entries that are missing from the current store, once. Entries already present (by id),
    /// placeholders, and days already recorded for the same location are skipped.
    /// Returns the number of entries added, or nil if the old store couldn't be read (retried next launch).
    @discardableResult
    static func recover(from url: URL, into persister: DataPersister, defaults: UserDefaults = .standard) -> Int? {
        guard !defaults.bool(forKey: completedKey) else { return 0 }
        guard FileManager.default.fileExists(atPath: url.path) else {
            defaults.set(true, forKey: completedKey)
            return 0
        }
        guard let rows = readEntries(at: url) else {
            FileLogger.shared.log("Recovery: Couldn't read the previous store; will retry.")
            return nil
        }

        let existingIDs = Set(persister.fetchAllEntries().compactMap(\.id))
        var added = 0
        for row in rows where !existingIDs.contains(row.id) && !Constants.isPlaceholder(row.locationName) {
            let zone = LegacyDay.timeZone(locationName: row.locationName, latitude: row.latitude, longitude: row.longitude)
            let dto = ResidencyLogDTO(
                date: row.date,
                locationName: row.locationName,
                latitude: row.latitude ?? 0,
                longitude: row.longitude ?? 0,
                isPending: false,
                status: row.status ?? Constants.verified,
                dayKey: row.dayKey ?? LegacyDay.dayKey(date: row.date, timeZone: zone),
                source: EntrySource.backup.rawValue,
                timeZoneIdentifier: zone.identifier
            )
            if persister.restoreEntry(dto) {
                added += 1
                FileLogger.shared.log("Recovery: Restored \(row.locationName) on \(dto.dayKey ?? "?").")
            }
        }
        defaults.set(true, forKey: completedKey)
        FileLogger.shared.log("Recovery: Checked \(rows.count) entries in the previous store; restored \(added).")
        return added
    }

    struct Row {
        let id: String
        let date: Date
        let locationName: String
        let latitude: Double?
        let longitude: Double?
        let status: String?
        let dayKey: String?
    }

    /// Reads entries straight from the SQLite file, so the old store is never migrated or synced.
    /// It's opened read-write only so SQLite can attach its write-ahead log (a read-only connection
    /// can't create the log's index file); nothing is written to it.
    static func readEntries(at url: URL) -> [Row]? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        defer { sqlite3_close(db) }

        // The first schema version had no day key column.
        let columns = "ZID, ZDATE, ZLOCATIONNAME, ZLATITUDE, ZLONGITUDE, ZSTATUS"
        var statement: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT \(columns), ZDAYKEY FROM ZRESIDENCYTRACKER", -1, &statement, nil) != SQLITE_OK {
            sqlite3_finalize(statement)
            statement = nil
            guard sqlite3_prepare_v2(db, "SELECT \(columns), NULL FROM ZRESIDENCYTRACKER", -1, &statement, nil) == SQLITE_OK else {
                sqlite3_finalize(statement)
                return nil
            }
        }
        defer { sqlite3_finalize(statement) }

        func text(_ index: Int32) -> String? {
            sqlite3_column_text(statement, index).map { String(cString: $0) }
        }
        func double(_ index: Int32) -> Double? {
            sqlite3_column_type(statement, index) == SQLITE_NULL ? nil : sqlite3_column_double(statement, index)
        }

        var rows: [Row] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let id = text(0), let seconds = double(1), let name = text(2) else { continue }
            rows.append(Row(
                id: id,
                date: Date(timeIntervalSinceReferenceDate: seconds),
                locationName: name,
                latitude: double(3),
                longitude: double(4),
                status: text(5),
                dayKey: text(6)
            ))
        }
        return rows
    }
}
