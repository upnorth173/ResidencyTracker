import Foundation

/// How a planned trip would change one location's (or group's) count.
struct TripImpact: Identifiable, Hashable {
    let year: Int
    let before: LocationStat?
    let after: LocationStat

    var id: String { "\(year)|\(after.id)" }

    /// True when the trip itself tips the location over its threshold.
    var crossesThreshold: Bool {
        after.isMet && !(before?.isMet ?? false)
    }
}

enum TripPlanner {
    /// Adds hypothetical days in `location` from `start` through `end` (inclusive) and compares the
    /// stats with and without them. Rolling windows are measured at the end of the trip.
    /// The hypothetical entries are never inserted into the store.
    static func simulate(allRecords: [ResidencyTracker], location: String, start: Date, end: Date, today: Date = Date(), calendar: Calendar = .current) -> [TripImpact] {
        var planned: [ResidencyTracker] = []
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while day <= last {
            planned.append(ResidencyTracker(date: day.addingTimeInterval(12 * 3600), locationName: location, latitude: 0, longitude: 0, source: .manual))
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
            day = next
        }

        let key = LocationKey.key(forName: location)
        let evaluationDate = max(today, last)
        let years = Set(planned.compactMap { DayKey.year(of: $0.effectiveDayKey) }).sorted()

        return years.flatMap { year -> [TripImpact] in
            let before = ResidencyStats.compute(allRecords: allRecords, year: year, today: evaluationDate)
            let after = ResidencyStats.compute(allRecords: allRecords + planned, year: year, today: evaluationDate)
            return after
                .filter { $0.memberKeys.contains(key) }
                .map { stat in TripImpact(year: year, before: before.first { $0.id == stat.id }, after: stat) }
        }
    }
}
