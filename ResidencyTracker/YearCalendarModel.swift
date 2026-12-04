import Foundation
import UIKit

/// Colors for the year calendar, shared by the app and the PDF.
/// Every cell is adjacent to many others, so only three locations get their own hue (the most a
/// palette can keep distinguishable for every pair, including with color-vision deficiencies);
/// the rest are "Other". Missing days use the reserved status red and always appear in the legend.
enum CalendarPalette {
    private static let seriesLight = ["#2a78d6", "#eb6834", "#1baf7a"]
    private static let seriesDark = ["#3987e5", "#d95926", "#199e70"]
    static let maxSeries = seriesLight.count

    static func series(_ index: Int) -> UIColor {
        dynamic(light: seriesLight[index], dark: seriesDark[index])
    }

    static let other = dynamic(light: "#a3a29c", dark: "#6b6a65")
    static let missing = UIColor(hex: "#d03b3b")
    static let empty = dynamic(light: "#ecebe7", dark: "#2c2c2a")

    private static func dynamic(light: String, dark: String) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) }
    }
}

extension UIColor {
    convenience init(hex: String) {
        let value = UInt64(hex.dropFirst(), radix: 16) ?? 0
        self.init(
            red: CGFloat((value >> 16) & 0xff) / 255,
            green: CGFloat((value >> 8) & 0xff) / 255,
            blue: CGFloat(value & 0xff) / 255,
            alpha: 1
        )
    }
}

/// One day of the year calendar.
struct CalendarDay: Identifiable, Hashable {
    enum State: Hashable {
        /// One or more locations recorded; colors in display order.
        case recorded([CalendarSlot])
        /// Only a pending (unresolved) entry.
        case pending
        /// A past day with no entry, within the tracked period.
        case missing
        /// Before tracking began, or still to come.
        case none
    }

    let date: Date
    let key: String
    let locations: [String]
    let state: State

    var id: String { key }
}

enum CalendarSlot: Hashable {
    case series(Int)
    case other

    var color: UIColor {
        switch self {
        case .series(let index): CalendarPalette.series(index)
        case .other: CalendarPalette.other
        }
    }
}

/// A year of days, grouped by month, with each day's locations mapped to calendar colors.
struct YearCalendarModel {
    struct Month: Identifiable {
        let month: Int
        let name: String
        /// Blank cells before the 1st so days line up under their weekday.
        let leadingBlanks: Int
        let days: [CalendarDay]

        var id: Int { month }
    }

    struct LegendItem: Hashable {
        let name: String
        let color: UIColor
        let isOutline: Bool
    }

    let year: Int
    let months: [Month]
    let legend: [LegendItem]

    init(year: Int, allRecords: [ResidencyTracker], today: Date = Date(), calendar: Calendar = .current) {
        self.year = year

        // The most-visited locations of the year get the series colors.
        let stats = ResidencyStats.compute(ResidencyStats.records(allRecords, inYear: year))
        var slots: [String: CalendarSlot] = [:]
        for (index, stat) in stats.prefix(CalendarPalette.maxSeries).enumerated() {
            for key in stat.memberKeys {
                slots[key] = .series(index)
            }
        }

        var legend = stats.prefix(CalendarPalette.maxSeries).enumerated().map { index, stat in
            LegendItem(name: stat.name, color: CalendarPalette.series(index), isOutline: false)
        }
        if stats.count > CalendarPalette.maxSeries {
            legend.append(LegendItem(name: "Other", color: CalendarPalette.other, isOutline: false))
        }

        var locationsByDay: [String: [(key: String, name: String)]] = [:]
        var pendingDays = Set<String>()
        for record in allRecords {
            let key = record.effectiveDayKey
            if record.countsTowardResidency {
                let locationKey = record.locationKey
                if !(locationsByDay[key]?.contains { $0.key == locationKey } ?? false) {
                    let name = LocationKey.displayName(forKey: locationKey, fallback: record.locationName ?? "")
                    locationsByDay[key, default: []].append((locationKey, name))
                }
            } else if record.status == Constants.pending {
                pendingDays.insert(key)
            }
        }
        let missing = Set(ResidencyStats.missingDays(in: year, allRecords: allRecords, today: today, calendar: calendar).map { DayKey.make(for: $0, calendar: calendar) })
        if !missing.isEmpty {
            legend.append(LegendItem(name: "No entry", color: CalendarPalette.missing, isOutline: true))
        }
        self.legend = legend

        let monthSymbols = calendar.shortMonthSymbols
        months = (1...12).compactMap { month in
            guard let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)),
                  let range = calendar.range(of: .day, in: .month, for: first) else { return nil }
            let weekday = calendar.component(.weekday, from: first)
            let leadingBlanks = (weekday - calendar.firstWeekday + 7) % 7

            let days = range.compactMap { day -> CalendarDay? in
                guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
                let key = DayKey.make(for: date, calendar: calendar)
                let dayLocations = locationsByDay[key] ?? []
                let locations = dayLocations.map(\.name)
                let state: CalendarDay.State
                if !locations.isEmpty {
                    // Order by slot so split cells always put the same color first.
                    let daySlots = dayLocations.map { slots[$0.key] ?? .other }
                    state = .recorded(Array(Set(daySlots)).sorted { $0.sortIndex < $1.sortIndex })
                } else if pendingDays.contains(key) {
                    state = .pending
                } else if missing.contains(key) {
                    state = .missing
                } else {
                    state = .none
                }
                return CalendarDay(date: date, key: key, locations: locations, state: state)
            }
            return Month(month: month, name: monthSymbols[month - 1], leadingBlanks: leadingBlanks, days: days)
        }
    }

    /// Single-letter weekday headers starting on the calendar's first weekday.
    static func weekdaySymbols(calendar: Calendar = .current) -> [String] {
        let symbols = calendar.veryShortWeekdaySymbols
        let first = calendar.firstWeekday - 1
        return Array(symbols[first...] + symbols[..<first])
    }
}

private extension CalendarSlot {
    var sortIndex: Int {
        switch self {
        case .series(let index): index
        case .other: Int.max
        }
    }
}
