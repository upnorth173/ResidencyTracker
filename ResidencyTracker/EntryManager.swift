import Foundation
import SwiftData
import SwiftUI

@MainActor
class EntryManager {
    private var modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    private func dayRange(from startDate: Date, to endDate: Date) -> (start: Date, end: Date)? {
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: startDate)
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: endDate)) else { return nil }
        return (start, end)
    }

    /// Adds one entry per day in the range. Returns the number of days added (existing days are skipped).
    @discardableResult
    func addEntries(startDate: Date, endDate: Date, locationName: String, lat: Double?, lon: Double?) -> Int {
        let defaults = USState.coordinates(for: locationName)
        let finalLat = lat ?? defaults?.lat ?? 0.0
        let finalLon = lon ?? defaults?.lon ?? 0.0

        let calendar = Calendar.current
        let persister = SwiftDataPersister(modelContext: modelContext)
        let lastDay = calendar.startOfDay(for: endDate)
        var current = calendar.startOfDay(for: startDate)
        var added = 0

        while current <= lastDay {
            if persister.insertEntryIfUnique(date: current, locationName: locationName, latitude: finalLat, longitude: finalLon) {
                added += 1
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = nextDay
        }
        return added
    }

    private func entries(from startDate: Date, to endDate: Date, state: String) -> [ResidencyTracker] {
        guard let range = dayRange(from: startDate, to: endDate) else { return [] }
        let key = ResidencyStats.groupingKey(state)
        let all = (try? modelContext.fetch(FetchDescriptor<ResidencyTracker>())) ?? []
        return all.filter { log in
            let date = log.date ?? .distantPast
            return date >= range.start && date < range.end && ResidencyStats.groupingKey(log.locationName) == key
        }
    }

    /// Returns the number of entries modified.
    @discardableResult
    func modifyEntries(startDate: Date, endDate: Date, state: String, newName: String, newLat: Double?, newLon: Double?) -> Int {
        let logsToModify = entries(from: startDate, to: endDate, state: state)
        for entry in logsToModify {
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
