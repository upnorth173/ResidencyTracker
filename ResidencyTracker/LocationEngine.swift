import Foundation
import CoreLocation
import UIKit

/// Decides whether a resolved location should become a new entry.
/// Each `TrackerManager` owns its own engine, so state doesn't leak between instances (or tests).
/// Runs on the main actor, like the store it writes to, so checking and inserting happen without
/// suspending in between and two fixes can never both pass the check.
@MainActor
final class LocationEngine {
    private var lastProcessedLocation: CLLocation?
    private var lastProcessedKey: String?
    private let distanceThresholdMeters: CLLocationDistance = 1000
    private let dataPersister: DataPersister

    init(dataPersister: DataPersister) {
        self.dataPersister = dataPersister
    }

    private var cooldownMinutes: TimeInterval {
        // Requires UIDevice.isBatteryMonitoringEnabled, which the app delegate turns on at launch.
        let batteryLevel = UIDevice.current.batteryLevel
        if batteryLevel > 0 && batteryLevel < 0.2 {
            return 120 // Longer cooldown on low battery
        }
        return 60
    }

    /// Records the location if it's for a new day/location, or far enough from the last one.
    /// Returns true if a new entry was inserted.
    @discardableResult
    func process(location: CLLocation, state: String, source: EntrySource = .location) -> Bool {
        let dayKey = DayKey.make(for: location.timestamp)
        let processKey = "\(dayKey)|\(LocationKey.key(forName: state))"

        // Skip repeated fixes for the same place on the same day within the cooldown.
        // A new day always gets through, so midnight rollovers are never lost.
        if processKey == lastProcessedKey, let last = lastProcessedLocation {
            let timeDiff = location.timestamp.timeIntervalSince(last.timestamp)
            let distDiff = location.distance(from: last)
            if timeDiff < cooldownMinutes * 60 && distDiff < distanceThresholdMeters {
                return false
            }
        }

        lastProcessedLocation = location
        lastProcessedKey = processKey

        return dataPersister.insertEntryIfUnique(
            date: location.timestamp,
            locationName: state,
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            source: source
        )
    }
}
