import Foundation
import CoreLocation
import Photos

/// A missing day that photos place somewhere.
struct PhotoSuggestion: Identifiable, Hashable {
    let dayKey: String
    let date: Date
    let locationName: String
    let latitude: Double
    let longitude: Double
    let photoCount: Int

    var id: String { "\(dayKey)|\(locationName)" }
}

/// Looks for photos taken on missing days and works out where they were taken.
/// Photos never leave the device; only their capture date and location are read.
@MainActor
final class PhotoSuggester {
    /// Reverse geocoding is rate-limited, so at most this many days are resolved per search.
    static let maximumDays = 60

    private let geocoder: GeocoderService

    init(geocoder: GeocoderService = AppleGeocoderService()) {
        self.geocoder = geocoder
    }

    /// Asks for photo library access if needed. Limited access works too; only the chosen photos are searched.
    func requestAccess() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }

    func suggestions(for gaps: [DayGap], calendar: Calendar = .current) async -> [PhotoSuggestion] {
        var locationsByDay: [String: (date: Date, locations: [CLLocation])] = [:]

        for gap in gaps {
            guard let end = calendar.date(byAdding: .day, value: 1, to: gap.end) else { continue }
            let options = PHFetchOptions()
            options.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate < %@", gap.start as NSDate, end as NSDate)
            let assets = PHAsset.fetchAssets(with: options)
            assets.enumerateObjects { asset, _, _ in
                guard let date = asset.creationDate, let location = asset.location else { return }
                let key = DayKey.make(for: date, calendar: calendar)
                locationsByDay[key, default: (calendar.startOfDay(for: date), [])].locations.append(location)
            }
        }

        var suggestions: [PhotoSuggestion] = []
        for (dayKey, day) in locationsByDay.sorted(by: { $0.key < $1.key }).prefix(Self.maximumDays) {
            // A day's photos are usually in one place; use the middle one as representative.
            let representative = day.locations[day.locations.count / 2]
            guard let name = await geocoder.reverseGeocode(location: representative) else { continue }
            suggestions.append(PhotoSuggestion(
                dayKey: dayKey,
                date: day.date.addingTimeInterval(12 * 3600),
                locationName: name,
                latitude: representative.coordinate.latitude,
                longitude: representative.coordinate.longitude,
                photoCount: day.locations.count
            ))
        }
        return suggestions
    }
}
