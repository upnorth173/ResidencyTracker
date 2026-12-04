import Foundation
import SwiftData

/// Unambiguous name for the model type. The class shares its name with the module,
/// which makes `ResidencyTracker.ResidencyTracker` awkward in tests and other modules.
typealias ResidencyLog = ResidencyTracker

/// How an entry came to exist. Stored as a string so new cases never break older data.
nonisolated enum EntrySource: String, Codable, Sendable, CaseIterable {
    /// A location update from Core Location.
    case location
    /// A visit (arrival or departure) detected by Core Location.
    case visit
    /// Added by hand in Manage Entries or Missing Days.
    case manual
    /// Restored from a backup that didn't record a source.
    case backup
    /// Suggested from the date and location of photos, and confirmed by the user.
    case photos

    var displayName: String {
        switch self {
        case .location: String(localized: "Automatic (location)")
        case .visit: String(localized: "Automatic (visit)")
        case .manual: String(localized: "Manual entry")
        case .backup: String(localized: "Restored from backup")
        case .photos: String(localized: "From photos")
        }
    }

    /// Short label for tight layouts such as the PDF table.
    var shortName: String {
        switch self {
        case .location, .visit: String(localized: "Automatic")
        case .manual: String(localized: "Manual")
        case .backup: String(localized: "Restored")
        case .photos: String(localized: "Photos")
        }
    }
}

extension ResidencyTracker {
    /// The entry's calendar day, falling back to the device's current calendar for legacy entries.
    var effectiveDayKey: String {
        dayKey ?? DayKey.make(for: date ?? .distantPast)
    }

    var normalizedLocationName: String {
        (locationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// What days are grouped by: the location code, or a key derived from the name for entries without one.
    var locationKey: String {
        locationCode ?? LocationKey.key(forName: locationName)
    }

    /// True for real, resolved places that should count toward residency days.
    var countsTowardResidency: Bool {
        !Constants.isPlaceholder(locationName) && status != Constants.pending
    }

    var entrySource: EntrySource? {
        source.flatMap(EntrySource.init(rawValue:))
    }

    var wasEdited: Bool {
        modifiedAt != nil
    }

    /// Time zone the entry was recorded in, or the current one for entries made before it was stored.
    var recordedTimeZone: TimeZone {
        timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    /// Date and time as seen where the entry was recorded, with the zone abbreviation (e.g. "Mar 10, 2024, 3:30 PM PST").
    var formattedRecordedDateTime: String {
        guard let date else { return effectiveDayKey }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.timeZone = recordedTimeZone
        let zone = recordedTimeZone.abbreviation(for: date) ?? recordedTimeZone.identifier
        return "\(formatter.string(from: date)) \(zone)"
    }

    /// Records that the entry was edited, keeping the first recorded location and updating the
    /// location code if it changes. Call before assigning the new name.
    func markEdited(newLocationName: String? = nil) {
        if let newLocationName, newLocationName != locationName {
            if originalLocationName == nil {
                originalLocationName = locationName
            }
            locationCode = LocationKey.code(forName: newLocationName)
        }
        modifiedAt = Date()
    }
}
