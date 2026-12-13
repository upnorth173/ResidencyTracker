import Foundation
import CoreLocation
import SwiftData

protocol DataPersister: AnyObject {
    func fetchAllEntries() -> [ResidencyTracker]
    func purgeAllDuplicates()
    /// Inserts an entry unless one already exists for the same day and location. Returns true if inserted.
    func insertEntryIfUnique(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String, dayKey: String?, source: EntrySource) -> Bool
    func insertEntry(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String, source: EntrySource)
    /// Restores a backed-up entry with its audit fields, unless the same day and location is already recorded.
    func restoreEntry(_ dto: ResidencyLogDTO) -> Bool
    /// Restores a backed-up evidence item unless one with the same id exists.
    func restoreEvidence(_ dto: EvidenceDTO) -> Bool
    func fetchAllEvidence() -> [Evidence]
    func fetchMostRecentEntry() -> ResidencyTracker?
    func fetchEntries(forDayKey dayKey: String) -> [ResidencyTracker]
    func fetchPendingLogs() -> [ResidencyTracker]
    func save()
    func migrateLocationNames()
    func migrateLocationCodes()
    func migrateUnknownToPending()
    /// Gives entries saved without a day key a permanent one (see `LegacyDay`).
    func backfillDayKeys()
    func checkDataIntegrity()
}

extension DataPersister {
    @discardableResult
    func insertEntryIfUnique(date: Date, locationName: String, latitude: Double, longitude: Double, source: EntrySource = .location) -> Bool {
        insertEntryIfUnique(date: date, locationName: locationName, latitude: latitude, longitude: longitude, isPending: false, status: Constants.verified, dayKey: nil, source: source)
    }

    func insertEntry(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String) {
        insertEntry(date: date, locationName: locationName, latitude: latitude, longitude: longitude, isPending: isPending, status: status, source: .location)
    }

    func fetchEntries(for date: Date) -> [ResidencyTracker] {
        fetchEntries(forDayKey: DayKey.make(for: date))
    }
}

@MainActor
class SwiftDataPersister: DataPersister {
    private var modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    func fetchAllEntries() -> [ResidencyTracker] {
        let descriptor = FetchDescriptor<ResidencyTracker>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    func purgeAllDuplicates() {
        struct EntryKey: Hashable {
            let day: String
            let location: String
        }

        // Only entries with a stored day key are compared. A legacy entry's day depends on the
        // device's current time zone, so after travel it could wrongly match the day before and
        // the only entry for a day would be deleted. Legacy entries get a key from backfillDayKeys().
        let groups = Dictionary(grouping: fetchAllEntries().filter { $0.dayKey != nil }) { entry in
            EntryKey(day: entry.effectiveDayKey, location: entry.locationKey)
        }

        var deletedCount = 0
        for (_, entries) in groups where entries.count > 1 {
            // Keep the earliest entry of each day/location pair: it records when you were first
            // there. Keeping the latest let a late-resolving pending entry replace the day's first
            // record over and over. Ties break on id, so every synced device picks the same survivor
            // and they can't delete each other's copy.
            let sortedEntries = entries.sorted { lhs, rhs in
                let (lhsDate, rhsDate) = (lhs.date ?? .distantFuture, rhs.date ?? .distantFuture)
                return lhsDate != rhsDate ? lhsDate < rhsDate : (lhs.id ?? "") < (rhs.id ?? "")
            }
            for entry in sortedEntries.dropFirst() {
                modelContext.delete(entry)
                deletedCount += 1
            }
        }
        if deletedCount > 0 {
            save()
            FileLogger.shared.log("DB: Purged \(deletedCount) duplicate entries.")
        }
    }

    func insertEntryIfUnique(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String, dayKey: String?, source: EntrySource) -> Bool {
        let key = dayKey ?? DayKey.make(for: date)
        guard !isRecorded(locationName, onDayKey: key) else { return false }

        let name = locationName.isEmpty ? Constants.pendingName : locationName
        let entry = ResidencyTracker(date: date, locationName: name, latitude: latitude, longitude: longitude, isPending: isPending, status: status, dayKey: key, source: source)
        modelContext.insert(entry)
        save()
        FileLogger.shared.log("DB: Inserted \(source.rawValue) entry for \(name) on \(key).")
        return true
    }

    func insertEntry(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String, source: EntrySource) {
        let name = locationName.isEmpty ? Constants.pendingName : locationName
        let entry = ResidencyTracker(date: date, locationName: name, latitude: latitude, longitude: longitude, isPending: isPending, status: status, source: source)
        modelContext.insert(entry)
        save()
    }

    func restoreEntry(_ dto: ResidencyLogDTO) -> Bool {
        let key = dto.dayKey ?? DayKey.make(for: dto.date)
        guard !isRecorded(dto.locationName, onDayKey: key) else { return false }

        let entry = ResidencyTracker(
            date: dto.date,
            locationName: dto.locationName.isEmpty ? Constants.pendingName : dto.locationName,
            latitude: dto.latitude,
            longitude: dto.longitude,
            isPending: dto.isPending,
            status: dto.status,
            dayKey: key,
            source: dto.source.flatMap(EntrySource.init(rawValue:)) ?? .backup,
            timeZoneIdentifier: dto.timeZoneIdentifier
        )
        entry.createdAt = dto.createdAt ?? entry.createdAt
        entry.modifiedAt = dto.modifiedAt
        entry.originalLocationName = dto.originalLocationName
        modelContext.insert(entry)
        save()
        return true
    }

    func restoreEvidence(_ dto: EvidenceDTO) -> Bool {
        let id = dto.id
        let existing = (try? modelContext.fetchCount(FetchDescriptor<Evidence>(predicate: #Predicate { $0.id == id }))) ?? 0
        guard existing == 0 else { return false }
        let evidence = Evidence(dayKey: dto.dayKey, title: dto.title, note: dto.note, fileName: dto.fileName, contentType: dto.contentType, data: dto.data)
        evidence.id = dto.id
        evidence.createdAt = dto.createdAt ?? evidence.createdAt
        modelContext.insert(evidence)
        save()
        return true
    }

    func fetchAllEvidence() -> [Evidence] {
        (try? modelContext.fetch(FetchDescriptor<Evidence>())) ?? []
    }

    private func isRecorded(_ locationName: String, onDayKey key: String) -> Bool {
        let locationKey = LocationKey.key(forName: locationName)
        guard fetchEntries(forDayKey: key).contains(where: { $0.locationKey == locationKey }) else { return false }
        FileLogger.shared.log("DB: \(locationName) already recorded for \(key). Skipping.")
        return true
    }

    func fetchMostRecentEntry() -> ResidencyTracker? {
        var descriptor = FetchDescriptor<ResidencyTracker>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    func fetchEntries(forDayKey dayKey: String) -> [ResidencyTracker] {
        let byKey = FetchDescriptor<ResidencyTracker>(predicate: #Predicate { $0.dayKey == dayKey })
        var results = (try? modelContext.fetch(byKey)) ?? []

        // Legacy entries have no dayKey; find them by date range (padded a day either side
        // for time zone differences) and match their computed key.
        if let start = ResidencyStats.date(forDayKey: dayKey),
           let lower = Calendar.current.date(byAdding: .day, value: -1, to: start),
           let upper = Calendar.current.date(byAdding: .day, value: 2, to: start) {
            let legacy = FetchDescriptor<ResidencyTracker>(predicate: #Predicate { entry in
                entry.dayKey == nil && entry.date != nil && entry.date! >= lower && entry.date! < upper
            })
            let legacyMatches = ((try? modelContext.fetch(legacy)) ?? []).filter { $0.effectiveDayKey == dayKey }
            results.append(contentsOf: legacyMatches)
        }
        return results
    }

    func fetchPendingLogs() -> [ResidencyTracker] {
        let pending = Constants.pending
        let descriptor = FetchDescriptor<ResidencyTracker>(predicate: #Predicate<ResidencyTracker> { $0.status == pending })
        return (try? modelContext.fetch(descriptor)) ?? []
    }

    func save() {
        do {
            try modelContext.save()
        } catch {
            FileLogger.shared.log("DB: Save failed: \(error.localizedDescription)")
        }
    }

    func migrateLocationNames() {
        var changed = false
        for entry in fetchAllEntries() {
            let name = (entry.locationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Normalize "City, ST", "ST" and "state" spellings to the full state name.
            guard let state = USState.find(inAddress: name), entry.locationName != state.name else { continue }
            entry.locationName = state.name
            changed = true
        }
        if changed {
            save()
            FileLogger.shared.log("DB: Normalized location names.")
        }
    }

    /// Gives entries without a location code one derived from their name. Existing codes are never
    /// overwritten, since a name recorded in another language may not resolve on this device.
    func migrateLocationCodes() {
        var updated = 0
        for entry in fetchAllEntries() where entry.locationCode == nil {
            guard let code = LocationKey.code(forName: entry.locationName) else { continue }
            entry.locationCode = code
            updated += 1
        }
        if updated > 0 {
            save()
            FileLogger.shared.log("DB: Added location codes to \(updated) entries.")
        }
    }

    func migrateUnknownToPending() {
        var changed = false
        for entry in fetchAllEntries() where entry.normalizedLocationName == Constants.unknown.lowercased() {
            entry.locationName = Constants.pendingName
            entry.isPending = true
            entry.status = Constants.pending
            changed = true
        }
        if changed {
            save()
            FileLogger.shared.log("DB: Migrated 'Unknown' entries to 'Pending'.")
        }
    }

    func backfillDayKeys() {
        let descriptor = FetchDescriptor<ResidencyTracker>(predicate: #Predicate { $0.dayKey == nil && $0.date != nil })
        let legacy = (try? modelContext.fetch(descriptor)) ?? []
        guard !legacy.isEmpty else { return }
        for entry in legacy {
            guard let date = entry.date else { continue }
            let zone = entry.timeZoneIdentifier.flatMap(TimeZone.init(identifier:))
                ?? LegacyDay.timeZone(locationName: entry.locationName, latitude: entry.latitude, longitude: entry.longitude)
            entry.dayKey = LegacyDay.dayKey(date: date, timeZone: zone)
            entry.timeZoneIdentifier = zone.identifier
        }
        save()
        FileLogger.shared.log("DB: Gave \(legacy.count) older entries a permanent day.")
    }

    func checkDataIntegrity() {
        var foundCorruption = false
        // Manual entries may legitimately have no coordinates (countries have no default center).
        for entry in fetchAllEntries() where entry.status != Constants.error && entry.entrySource != .manual {
            if entry.latitude == 0 && entry.longitude == 0 && !Constants.isPlaceholder(entry.locationName) {
                entry.status = Constants.error
                foundCorruption = true
                FileLogger.shared.log("DB Integrity: Flagged entry with no coordinates on \(entry.effectiveDayKey)")
            }
        }
        if foundCorruption {
            save()
        }
    }
}
