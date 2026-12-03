import Foundation

/// Days spent in one location during a period.
struct LocationStat: Identifiable, Hashable {
    let name: String
    /// Distinct calendar days with at least one entry in this location.
    let days: Int
    /// Days on which this was the only location recorded.
    let uniqueDays: Int

    var id: String { name }
    var isMet: Bool { days >= Constants.residencyThreshold }
}

/// Residency day counting shared by the dashboard and the PDF report, so both always agree.
enum ResidencyStats {
    /// Case- and whitespace-insensitive key used to group location names.
    static func groupingKey(_ name: String?) -> String {
        (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Records whose recorded day falls in the given year.
    static func records(_ records: [ResidencyTracker], inYear year: Int) -> [ResidencyTracker] {
        records.filter { DayKey.year(of: $0.effectiveDayKey) == year }
    }

    /// Years that have data, plus the current year, newest first.
    static func availableYears(_ records: [ResidencyTracker]) -> [Int] {
        var years = Set(records.compactMap { DayKey.year(of: $0.effectiveDayKey) })
        years.insert(Calendar.current.component(.year, from: Date()))
        return years.sorted(by: >)
    }

    /// Counts distinct days per location. Pending and placeholder entries are excluded.
    static func compute(_ records: [ResidencyTracker]) -> [LocationStat] {
        var displayNames: [String: String] = [:]
        var daysByLocation: [String: Set<String>] = [:]
        var locationsByDay: [String: Set<String>] = [:]

        for record in records where record.countsTowardResidency {
            let key = groupingKey(record.locationName)
            let day = record.effectiveDayKey
            if displayNames[key] == nil {
                let raw = (record.locationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                displayNames[key] = USState.lookup(raw)?.name ?? raw
            }
            daysByLocation[key, default: []].insert(day)
            locationsByDay[day, default: []].insert(key)
        }

        var uniqueDays: [String: Int] = [:]
        for (_, locations) in locationsByDay where locations.count == 1 {
            if let only = locations.first {
                uniqueDays[only, default: 0] += 1
            }
        }

        return daysByLocation
            .map { key, days in
                LocationStat(name: displayNames[key] ?? key, days: days.count, uniqueDays: uniqueDays[key] ?? 0)
            }
            .sorted { $0.days != $1.days ? $0.days > $1.days : $0.name < $1.name }
    }
}
