import Foundation

/// How many days in which period a jurisdiction counts, and what reaching that number means.
/// These are common statutory tests, simplified; they don't replace professional tax advice.
nonisolated struct ResidencyRule: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        /// Reaching the threshold makes you a resident (the usual tax test).
        case residency
        /// The threshold is the most days you're allowed to stay (e.g. the Schengen 90/180 rule).
        case stayLimit
    }

    enum Period: Hashable, Sendable {
        case calendarYear
        /// A tax year starting on the given month and day, e.g. 6 April in the UK.
        case taxYear(startMonth: Int, startDay: Int)
        /// A window of this many days ending today (or at the end of the selected year).
        case rolling(days: Int)
    }

    let threshold: Int
    /// True when the test is "more than `threshold` days" rather than "at least".
    let requiresMoreThan: Bool
    let period: Period
    let kind: Kind
    let summary: String

    /// The number of days at which the rule is met.
    var requiredDays: Int {
        requiresMoreThan ? threshold + 1 : threshold
    }

    func isMet(days: Int) -> Bool {
        days >= requiredDays
    }

    static let standard = ResidencyRule(
        threshold: Constants.residencyThreshold,
        requiresMoreThan: false,
        period: .calendarYear,
        kind: .residency,
        summary: String(localized: "183 or more days in a calendar year")
    )

    /// Rules that differ from the 183-day calendar-year default, keyed by location code.
    private static let overrides: [String: ResidencyRule] = [
            "US-NY": ResidencyRule(
                threshold: 183, requiresMoreThan: true, period: .calendarYear, kind: .residency,
                summary: String(localized: "More than 183 days in a calendar year (New York statutory residency)")
            ),
            "GB": ResidencyRule(
                threshold: 183, requiresMoreThan: false, period: .taxYear(startMonth: 4, startDay: 6), kind: .residency,
                summary: String(localized: "183 or more days in the UK tax year (6 April – 5 April)")
            ),
            "AU": ResidencyRule(
                threshold: 183, requiresMoreThan: false, period: .taxYear(startMonth: 7, startDay: 1), kind: .residency,
                summary: String(localized: "183 or more days in the Australian income year (1 July – 30 June)")
            ),
            "NZ": ResidencyRule(
                threshold: 183, requiresMoreThan: true, period: .rolling(days: 365), kind: .residency,
                summary: String(localized: "More than 183 days in any 12-month period (New Zealand)")
            )
    ]

    /// The rule for a single state or country, by name.
    static func rule(for locationName: String) -> ResidencyRule {
        rule(forKey: LocationKey.key(forName: locationName))
    }

    /// The rule for a location key (see `LocationKey`).
    static func rule(forKey key: String) -> ResidencyRule {
        overrides[key] ?? .standard
    }

    /// Short description of the period that `days` were counted over, e.g. "2024–25 tax year".
    func periodLabel(year: Int) -> String {
        switch period {
        case .calendarYear: String(year)
        case .taxYear: String(localized: "\(String(year))–\(String(format: "%02d", (year + 1) % 100)) tax year")
        case .rolling(let days): localizedInflected("last ^[\(days) day](inflect: true)")
        }
    }

    /// First and last days (inclusive) of the period that applies to `year`.
    /// Rolling windows end today, or on 31 December for past years.
    func window(year: Int, today: Date = Date(), calendar: Calendar = .current) -> (start: Date, end: Date)? {
        switch period {
        case .calendarYear:
            guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                  let end = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) else { return nil }
            return (start, end)
        case .taxYear(let month, let day):
            guard let start = calendar.date(from: DateComponents(year: year, month: month, day: day)),
                  let nextStart = calendar.date(byAdding: .year, value: 1, to: start),
                  let end = calendar.date(byAdding: .day, value: -1, to: nextStart) else { return nil }
            return (start, end)
        case .rolling(let days):
            guard let yearEnd = calendar.date(from: DateComponents(year: year, month: 12, day: 31)) else { return nil }
            let end = min(calendar.startOfDay(for: today), yearEnd)
            guard let start = calendar.date(byAdding: .day, value: -(days - 1), to: end) else { return nil }
            return (start, end)
        }
    }
}

/// Several locations whose days count together, such as the Schengen Area.
nonisolated struct ResidencyGroup: Sendable {
    let name: String
    let memberKeys: Set<String>
    let rule: ResidencyRule

    static let schengen: ResidencyGroup = {
        let codes = [
            "AT", "BE", "BG", "HR", "CZ", "DK", "EE", "FI", "FR", "DE", "GR", "HU", "IS", "IT",
            "LV", "LI", "LT", "LU", "MT", "NL", "NO", "PL", "PT", "RO", "SK", "SI", "ES", "SE", "CH"
        ]
        return ResidencyGroup(
            name: String(localized: "Schengen Area"),
            memberKeys: Set(codes),
            rule: ResidencyRule(
                threshold: 90, requiresMoreThan: false, period: .rolling(days: 180), kind: .stayLimit,
                summary: String(localized: "No more than 90 days in any 180-day period across all Schengen countries")
            )
        )
    }()

    static let all: [ResidencyGroup] = [.schengen]
}
