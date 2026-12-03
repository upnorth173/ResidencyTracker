import Foundation
import CoreLocation
import SwiftData

protocol DataPersister: AnyObject {
    func fetchAllEntries() -> [ResidencyTracker]
    func purgeAllDuplicates()
    /// Inserts an entry unless one already exists for the same day and location. Returns true if inserted.
    func insertEntryIfUnique(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String, dayKey: String?) -> Bool
    func insertEntry(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String)
    func fetchMostRecentEntry() -> ResidencyTracker?
    func fetchEntries(forDayKey dayKey: String) -> [ResidencyTracker]
    func fetchPendingLogs() -> [ResidencyTracker]
    func save()
    func migrateLocationNames()
    func migrateUnknownToPending()
    func checkDataIntegrity()
}

extension DataPersister {
    @discardableResult
    func insertEntryIfUnique(date: Date, locationName: String, latitude: Double, longitude: Double) -> Bool {
        insertEntryIfUnique(date: date, locationName: locationName, latitude: latitude, longitude: longitude, isPending: false, status: Constants.verified, dayKey: nil)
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

        let groups = Dictionary(grouping: fetchAllEntries()) { entry in
            EntryKey(day: entry.effectiveDayKey, location: entry.normalizedLocationName)
        }

        var deletedCount = 0
        for (_, entries) in groups where entries.count > 1 {
            // Keep the most recent entry of each day/location pair.
            let sortedEntries = entries.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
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

    func insertEntryIfUnique(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String, dayKey: String?) -> Bool {
        let key = dayKey ?? DayKey.make(for: date)
        let normalizedName = locationName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if fetchEntries(forDayKey: key).contains(where: { $0.normalizedLocationName == normalizedName }) {
            FileLogger.shared.log("DB: \(locationName) already recorded for \(key). Skipping.")
            return false
        }

        let name = locationName.isEmpty ? Constants.pendingName : locationName
        let entry = ResidencyTracker(date: date, locationName: name, latitude: latitude, longitude: longitude, isPending: isPending, status: status, dayKey: key)
        modelContext.insert(entry)
        save()
        FileLogger.shared.log("DB: Inserted entry for \(name) on \(key).")
        return true
    }

    func insertEntry(date: Date, locationName: String, latitude: Double, longitude: Double, isPending: Bool, status: String) {
        let name = locationName.isEmpty ? Constants.pendingName : locationName
        let entry = ResidencyTracker(date: date, locationName: name, latitude: latitude, longitude: longitude, isPending: isPending, status: status)
        modelContext.insert(entry)
        save()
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
        if let start = dayStart(for: dayKey),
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

    func checkDataIntegrity() {
        var foundCorruption = false
        for entry in fetchAllEntries() where entry.status != Constants.error {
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

    private func dayStart(for dayKey: String) -> Date? {
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
