import Foundation
import CoreLocation
import SwiftData

/// Launch configuration for UI tests: an in-memory store with sample data and no real location services.
/// Launch with `-uiTesting`; add `-uiTestingNeedsPermission` to start before location access is granted.
enum UITestSupport {
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTesting")
    }

    static var needsPermission: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTestingNeedsPermission")
    }

    /// Sample data for the current year: ten days in Utah, a two-day gap, then three in Nevada through yesterday.
    /// Seeds nothing in the first two weeks of January, when that wouldn't fit in the year.
    static func seed(_ context: ModelContext, today: Date = Date()) {
        let calendar = Calendar.current
        guard let start = calendar.date(byAdding: .day, value: -15, to: calendar.startOfDay(for: today)),
              calendar.component(.year, from: start) == calendar.component(.year, from: today) else { return }
        for offset in 0..<15 where offset != 10 && offset != 11 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: start)?.addingTimeInterval(12 * 3600) else { continue }
            let name = offset < 10 ? "Utah" : "Nevada"
            context.insert(ResidencyTracker(date: date, locationName: name, latitude: 39.3, longitude: -111.1, source: .location))
        }
        try? context.save()
    }
}

/// Location provider for UI tests: never touches Core Location.
final class StubLocationProvider: LocationProvider {
    weak var delegate: LocationProviderDelegate?
    var authorization: LocationAuthorization

    init(authorization: LocationAuthorization) {
        self.authorization = authorization
    }

    func start() {}
    func requestLocation() {}
    func updateAccuracyForState(isForeground: Bool) {}

    func requestAuthorization() {
        authorization = LocationAuthorization(status: .authorizedAlways, isReducedAccuracy: false)
        delegate?.didChangeAuthorization(authorization)
    }
}

/// Geocoder for UI tests: resolves nothing, so no network requests are made.
final class StubGeocoderService: GeocoderService {
    func reverseGeocode(location: CLLocation) async -> String? { nil }
}
