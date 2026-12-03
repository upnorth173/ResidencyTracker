import Foundation
import SwiftData

@Model
final class ResidencyTracker: Identifiable {
    var id: String?
    var date: Date?
    var locationName: String?
    var latitude: Double?
    var longitude: Double?
    var isPending: Bool?
    var status: String?
    /// Calendar day ("yyyy-MM-dd") in the time zone where the entry was recorded.
    /// Optional so existing stores migrate automatically; older entries fall back to `date`.
    var dayKey: String?

    init(date: Date, locationName: String = Constants.locating, latitude: Double, longitude: Double, isPending: Bool = false, status: String = Constants.verified, dayKey: String? = nil) {
        self.id = UUID().uuidString
        self.date = date
        self.locationName = locationName
        self.latitude = latitude
        self.longitude = longitude
        self.isPending = isPending
        self.status = status
        self.dayKey = dayKey ?? DayKey.make(for: date)
    }
}

/// Unambiguous name for the model type. The class shares its name with the module,
/// which makes `ResidencyTracker.ResidencyTracker` awkward in tests and other modules.
typealias ResidencyLog = ResidencyTracker

extension ResidencyTracker {
    /// The entry's calendar day, falling back to the device's current calendar for legacy entries.
    var effectiveDayKey: String {
        dayKey ?? DayKey.make(for: date ?? .distantPast)
    }

    var normalizedLocationName: String {
        (locationName ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// True for real, resolved places that should count toward residency days.
    var countsTowardResidency: Bool {
        !Constants.isPlaceholder(locationName) && status != Constants.pending
    }
}
