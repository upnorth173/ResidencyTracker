import Foundation
import SwiftData
import SwiftUI

@MainActor
class EntryManager {
    private var modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    /// Adds one manual entry per day in the range. Returns the number of days added (existing days are skipped).
    @discardableResult
    func addEntries(startDate: Date, endDate: Date, locationName: String, lat: Double?, lon: Double?) -> Int {
        let defaults = LocationCatalog.coordinates(for: locationName)
        let finalLat = lat ?? defaults?.lat ?? 0.0
        let finalLon = lon ?? defaults?.lon ?? 0.0

        let calendar = Calendar.current
        let persister = SwiftDataPersister(modelContext: modelContext)
        let lastDay = calendar.startOfDay(for: endDate)
        var current = calendar.startOfDay(for: startDate)
        var added = 0

        while current <= lastDay {
            if persister.insertEntryIfUnique(date: current, locationName: locationName, latitude: finalLat, longitude: finalLon, source: .manual) {
                added += 1
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = nextDay
        }
        return added
    }

    /// Entries for `state` whose recorded day falls in the range. Matching on the day key (not the
    /// instant) means entries recorded in another time zone are selected by the day they count for.
    func entries(from startDate: Date, to endDate: Date, state: String) -> [ResidencyTracker] {
        let startKey = DayKey.make(for: startDate)
        let endKey = DayKey.make(for: endDate)
        let key = LocationKey.key(forName: state)
        let all = (try? modelContext.fetch(FetchDescriptor<ResidencyTracker>())) ?? []
        return all.filter { log in
            let day = log.effectiveDayKey
            return day >= startKey && day <= endKey && log.locationKey == key
        }
    }

    /// Returns the number of entries modified.
    @discardableResult
    func modifyEntries(startDate: Date, endDate: Date, state: String, newName: String, newLat: Double?, newLon: Double?) -> Int {
        let logsToModify = entries(from: startDate, to: endDate, state: state)
        for entry in logsToModify {
            entry.markEdited(newLocationName: newName)
            entry.locationName = newName
            entry.latitude = newLat ?? entry.latitude
            entry.longitude = newLon ?? entry.longitude
        }
        try? modelContext.save()
        return logsToModify.count
    }

    /// Returns the number of entries deleted.
    @discardableResult
    func deleteEntries(startDate: Date, endDate: Date, state: String) -> Int {
        let logsToDelete = entries(from: startDate, to: endDate, state: state)
        for entry in logsToDelete {
            modelContext.delete(entry)
        }
        try? modelContext.save()
        return logsToDelete.count
    }
}
