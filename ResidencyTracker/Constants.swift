import Foundation
import UIKit

nonisolated enum Constants {
    // Placeholder location names
    static let unknown = "Unknown"
    static let pendingName = "Pending"
    static let locating = "Locating..."

    // Entry status values
    static let pending = "pending"
    static let verified = "verified"
    static let error = "error"

    /// Number of days in a calendar year required to meet a residency test.
    static let residencyThreshold = 183

    /// Location names that don't represent a real place and must never count toward residency days.
    static func isPlaceholder(_ name: String?) -> Bool {
        let normalized = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized.isEmpty
            || normalized == unknown.lowercased()
            || normalized == pendingName.lowercased()
            || normalized == locating.lowercased()
    }
}

/// Identifies the calendar day an entry belongs to ("yyyy-MM-dd").
/// The key is captured in the time zone where the entry was recorded so that
/// traveling across time zones later doesn't move the entry to a different day.
nonisolated enum DayKey {
    static func make(for date: Date, calendar: Calendar = .current) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    static func year(of key: String) -> Int? {
        Int(key.prefix(4))
    }
}

/// A localized string with automatic grammar agreement, for text built outside SwiftUI views.
/// Mark counted words with inflection markup, e.g. `"^[\(count) day](inflect: true) to go"`,
/// and they agree with the number ("1 day", "2 days") in every supported language.
nonisolated func localizedInflected(_ value: String.LocalizationValue) -> String {
    String(AttributedString(localized: value).characters)
}

enum DeviceRole {
    /// Only iPhones record locations automatically. Other devices (iPad, Mac) sync and
    /// display the iPhone's data via iCloud but never add entries for where they sit.
    static var isRecordingDevice: Bool {
        UIDevice.current.userInterfaceIdiom == .phone
    }
}
