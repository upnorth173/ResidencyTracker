import Foundation
import CoreLocation
import UIKit

/// Decides whether a resolved location should become a new entry.
/// Each `TrackerManager` owns its own engine, so state doesn't leak between instances (or tests).
actor LocationEngine {
    private var lastProcessedLocation: CLLocation?
    private var lastProcessedKey: String?
    private let distanceThresholdMeters: CLLocationDistance = 1000
    private let dataPersister: DataPersister

    init(dataPersister: DataPersister) {
        self.dataPersister = dataPersister
    }

    private func getCooldownMinutes() async -> TimeInterval {
        // Requires UIDevice.isBatteryMonitoringEnabled, which the app delegate turns on at launch.
        let batteryLevel = await MainActor.run { UIDevice.current.batteryLevel }
        if batteryLevel > 0 && batteryLevel < 0.2 {
            return 120 // Longer cooldown on low battery
        }
        return 60
    }

    /// Records the location if it's for a new day/location, or far enough from the last one.
    /// Returns true if a new entry was inserted.
    @discardableResult
    func process(location: CLLocation, state: String) async -> Bool {
        let dayKey = DayKey.make(for: location.timestamp)
        let processKey = "\(dayKey)|\(state.lowercased())"

        // Skip repeated fixes for the same place on the same day within the cooldown.
        // A new day always gets through, so midnight rollovers are never lost.
        if processKey == lastProcessedKey, let last = lastProcessedLocation {
            let timeDiff = location.timestamp.timeIntervalSince(last.timestamp)
            let distDiff = location.distance(from: last)
            let cooldownMinutes = await getCooldownMinutes()
            if timeDiff < cooldownMinutes * 60 && distDiff < distanceThresholdMeters {
                return false
            }
        }

        // Update before the await so concurrent calls for the same fix are skipped.
        lastProcessedLocation = location
        lastProcessedKey = processKey

        let persister = dataPersister
        return await MainActor.run {
            persister.insertEntryIfUnique(
                date: location.timestamp,
                locationName: state,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude
            )
        }
    }
}
