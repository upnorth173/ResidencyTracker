import Foundation

/// Days spent in one location (or group of locations) during a period.
struct LocationStat: Identifiable, Hashable {
    let name: String
    /// Distinct calendar days with at least one entry in this location, in the selected year.
    let days: Int
    /// Days on which this was the only location recorded.
    let uniqueDays: Int
    /// The test this location is measured against.
    let rule: ResidencyRule
    /// Days counted over the rule's own period (tax year, rolling window, ...).
    let ruleDays: Int
    /// Description of the period `ruleDays` covers, e.g. "2024" or "last 180 days".
    let periodLabel: String
    /// Normalized names of the locations included; more than one for groups such as the Schengen Area.
    let memberKeys: Set<String>

    init(name: String, days: Int, uniqueDays: Int, rule: ResidencyRule? = nil, ruleDays: Int? = nil, periodLabel: String = "", memberKeys: Set<String>? = nil) {
        self.name = name
        self.days = days
        self.uniqueDays = uniqueDays
        let keys = memberKeys ?? [LocationKey.key(forName: name)]
        self.rule = rule ?? (keys.count == 1 ? ResidencyRule.rule(forKey: keys.first ?? "") : .standard)
        self.ruleDays = ruleDays ?? days
        self.periodLabel = periodLabel
        self.memberKeys = keys
    }

    var id: String { name }
    var isGroup: Bool { memberKeys.count > 1 }
    var isMet: Bool { rule.isMet(days: ruleDays) }
    var daysRemaining: Int { max(rule.requiredDays - ruleDays, 0) }

    func includes(_ record: ResidencyTracker) -> Bool {
        memberKeys.contains(record.locationKey)
    }

    /// e.g. "Residency met", "12 days to go", "Limit reached", "30 days left".
    var statusText: String {
        switch rule.kind {
        case .residency: isMet ? String(localized: "Residency met") : localizedInflected("^[\(daysRemaining) day](inflect: true) to go")
        case .stayLimit: isMet ? String(localized: "Limit reached") : localizedInflected("^[\(daysRemaining) day](inflect: true) left")
        }
    }
}

/// Residency day counting shared by the dashboard, the PDF report, alerts and the widget, so they always agree.
enum ResidencyStats {
    /// Key used to group location names: the location code when known (see `LocationKey`).
    nonisolated static func groupingKey(_ name: String?) -> String {
        LocationKey.key(forName: name)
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

    /// Counts distinct days per location in the given records. Pending and placeholder entries are excluded.
    /// Rules are applied to the same days, so use `compute(allRecords:year:)` when tax-year or rolling rules matter.
    static func compute(_ records: [ResidencyTracker]) -> [LocationStat] {
        var displayNames: [String: String] = [:]
        var daysByLocation: [String: Set<String>] = [:]
        var locationsByDay: [String: Set<String>] = [:]

        for record in records where record.countsTowardResidency {
            let key = record.locationKey
            let day = record.effectiveDayKey
            if displayNames[key] == nil {
                let raw = (record.locationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                displayNames[key] = LocationKey.displayName(forKey: key, fallback: raw)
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
                LocationStat(name: displayNames[key] ?? key, days: days.count, uniqueDays: uniqueDays[key] ?? 0, memberKeys: [key])
            }
            .sorted { statOrder($0, $1) }
    }

    /// Stats for a year, with each location's rule applied over its own period, plus groups such as the Schengen Area.
    static func compute(allRecords: [ResidencyTracker], year: Int, today: Date = Date()) -> [LocationStat] {
        let counted = allRecords.filter(\.countsTowardResidency)
        var stats = compute(records(counted, inYear: year)).map { stat in
            LocationStat(
                name: stat.name,
                days: stat.days,
                uniqueDays: stat.uniqueDays,
                rule: stat.rule,
                ruleDays: days(in: counted, matching: stat.memberKeys, rule: stat.rule, year: year, today: today),
                periodLabel: stat.rule.periodLabel(year: year),
                memberKeys: stat.memberKeys
            )
        }

        for group in ResidencyGroup.all {
            let ruleDays = days(in: counted, matching: group.memberKeys, rule: group.rule, year: year, today: today)
            let yearDays = Set(records(counted, inYear: year).filter { group.memberKeys.contains($0.locationKey) }.map(\.effectiveDayKey)).count
            guard ruleDays > 0 || yearDays > 0 else { continue }
            stats.append(LocationStat(
                name: group.name,
                days: yearDays,
                uniqueDays: 0,
                rule: group.rule,
                ruleDays: ruleDays,
                periodLabel: group.rule.periodLabel(year: year),
                memberKeys: group.memberKeys
            ))
        }
        return stats.sorted { statOrder($0, $1) }
    }

    /// Distinct days with an entry in any of `keys`, inside the rule's period for `year`.
    static func days(in records: [ResidencyTracker], matching keys: Set<String>, rule: ResidencyRule, year: Int, today: Date = Date()) -> Int {
        guard let window = rule.window(year: year, today: today) else { return 0 }
        let startKey = DayKey.make(for: window.start)
        let endKey = DayKey.make(for: window.end)
        let days = records.lazy
            .filter { $0.countsTowardResidency && keys.contains($0.locationKey) }
            .map(\.effectiveDayKey)
            .filter { $0 >= startKey && $0 <= endKey }
        return Set(days).count
    }

    private static func statOrder(_ lhs: LocationStat, _ rhs: LocationStat) -> Bool {
        lhs.days != rhs.days ? lhs.days > rhs.days : lhs.name < rhs.name
    }
}

// MARK: - Projections

enum Projection: Equatable {
    /// At the current pace, the rule is met on this day.
    case reaches(Date)
    /// At the current pace, the rule won't be met before the period ends.
    case notThisPeriod
}

extension ResidencyStats {
    /// Extrapolates the days counted so far in the period to the day the rule would be met.
    /// Returns nil when there's nothing to project: already met, a rolling window, or a period that isn't in progress.
    static func projection(for stat: LocationStat, year: Int, today: Date = Date(), calendar: Calendar = .current) -> Projection? {
        guard !stat.isMet, stat.ruleDays > 0 else { return nil }
        if case .rolling = stat.rule.period { return nil }
        guard let window = stat.rule.window(year: year, today: today, calendar: calendar) else { return nil }

        let todayStart = calendar.startOfDay(for: today)
        guard todayStart >= window.start, todayStart <= window.end,
              let elapsed = calendar.dateComponents([.day], from: window.start, to: todayStart).day else { return nil }

        let rate = Double(stat.ruleDays) / Double(elapsed + 1)
        let daysNeeded = Int((Double(stat.daysRemaining) / rate).rounded(.up))
        guard let date = calendar.date(byAdding: .day, value: daysNeeded, to: todayStart), date <= window.end else {
            return .notThisPeriod
        }
        return .reaches(date)
    }
}

// MARK: - Coverage

/// A run of consecutive days with no entry.
struct DayGap: Identifiable, Hashable {
    let start: Date
    let end: Date
    let dayCount: Int

    var id: Date { start }
}

extension ResidencyStats {
    /// Days in the year with no entry at all, from the later of 1 January and the first day ever recorded,
    /// through yesterday (today is still in progress). Pending entries count as covered; they just need resolving.
    static func missingDays(in year: Int, allRecords: [ResidencyTracker], today: Date = Date(), calendar: Calendar = .current) -> [Date] {
        let covered = Set(allRecords.filter { $0.countsTowardResidency || $0.status == Constants.pending }.map(\.effectiveDayKey))
        guard let firstKey = allRecords.map(\.effectiveDayKey).min(),
              let firstDay = date(forDayKey: firstKey, calendar: calendar),
              let yearStart = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
              let yearEnd = calendar.date(from: DateComponents(year: year, month: 12, day: 31)),
              let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: today)) else { return [] }

        var current = max(yearStart, firstDay)
        let last = min(yearEnd, yesterday)
        var missing: [Date] = []
        while current <= last {
            if !covered.contains(DayKey.make(for: current, calendar: calendar)) {
                missing.append(current)
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: current) else { break }
            current = next
        }
        return missing
    }

    /// Groups missing days into runs of consecutive days.
    static func gaps(from missingDays: [Date], calendar: Calendar = .current) -> [DayGap] {
        var gaps: [DayGap] = []
        for day in missingDays.sorted() {
            if let last = gaps.last,
               let next = calendar.date(byAdding: .day, value: 1, to: last.end),
               calendar.isDate(next, inSameDayAs: day) {
                gaps[gaps.count - 1] = DayGap(start: last.start, end: day, dayCount: last.dayCount + 1)
            } else {
                gaps.append(DayGap(start: day, end: day, dayCount: 1))
            }
        }
        return gaps
    }

    /// Start of the day a "yyyy-MM-dd" key refers to, in the given calendar.
    static func date(forDayKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

extension DayGap {
    /// e.g. "Mar 3" or "Mar 3 – Mar 9, 2024".
    var formattedRange: String {
        if dayCount == 1 {
            return start.formatted(date: .abbreviated, time: .omitted)
        }
        return "\(start.formatted(.dateTime.month(.abbreviated).day())) – \(end.formatted(date: .abbreviated, time: .omitted))"
    }
}
