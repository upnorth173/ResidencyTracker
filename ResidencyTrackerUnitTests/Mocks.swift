import Foundation
import CoreLocation
import SwiftData
@testable import ResidencyTracker

final class MockLocationProvider: LocationProvider {
    weak var delegate: LocationProviderDelegate?
    private(set) var startCount = 0
    private(set) var requestCount = 0
    private(set) var authorizationRequestCount = 0
    var authorization = LocationAuthorization(status: .authorizedAlways, isReducedAccuracy: false)

    func start() { startCount += 1 }
    func requestAuthorization() { authorizationRequestCount += 1 }
    func requestLocation() { requestCount += 1 }
    func updateAccuracyForState(isForeground: Bool) {}
}

final class MockGeocoderService: GeocoderService {
    var result: String? = "TestState"
    private(set) var callCount = 0
    func reverseGeocode(location: CLLocation) async -> String? {
        callCount += 1
        return result
    }
}

/// An in-memory SwiftData store, so tests exercise the real persistence logic.
@MainActor
struct TestStore {
    let container: ModelContainer
    let persister: SwiftDataPersister

    var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelStore.makeInMemoryContainer()
        persister = SwiftDataPersister(modelContext: container.mainContext)
    }

    func allEntries() -> [ResidencyLog] {
        persister.fetchAllEntries()
    }
}

extension Date {
    /// A fixed local date/time for deterministic tests.
    static func local(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

func makeLocation(latitude: Double = 37.33, longitude: Double = -122.03, at timestamp: Date) -> CLLocation {
    CLLocation(
        coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
        altitude: 0,
        horizontalAccuracy: 50,
        verticalAccuracy: -1,
        timestamp: timestamp
    )
}
