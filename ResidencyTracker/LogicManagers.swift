import Foundation
import CoreLocation
import SwiftUI
import SwiftData

@MainActor
@Observable
class TrackerManager: LocationProviderDelegate {
    private let locationProvider: LocationProvider
    private let geocoderService: GeocoderService
    let dataPersister: DataPersister
    private let engine: LocationEngine

    /// False on devices that only view synced data (see `DeviceRole`).
    let isRecordingEnabled: Bool

    var lastSyncTime: Date? = nil
    var statusMessage: String
    private var isStationary: Bool = false
    private var hasStarted = false

    init(locationProvider: LocationProvider, geocoderService: GeocoderService, dataPersister: DataPersister, isRecordingEnabled: Bool? = nil) {
        self.locationProvider = locationProvider
        self.geocoderService = geocoderService
        self.dataPersister = dataPersister
        self.engine = LocationEngine(dataPersister: dataPersister)
        let isRecordingEnabled = isRecordingEnabled ?? DeviceRole.isRecordingDevice
        self.isRecordingEnabled = isRecordingEnabled
        self.statusMessage = isRecordingEnabled ? "Ready - Background Monitoring Active" : "Viewing Synced Data"

        self.locationProvider.delegate = self
        FileLogger.shared.log("TrackerManager: Initialized (recording \(isRecordingEnabled ? "enabled" : "disabled")).")
    }

    /// Starts location monitoring. Safe to call more than once.
    func start() {
        guard isRecordingEnabled, !hasStarted else { return }
        hasStarted = true
        locationProvider.start()

        // Request a fix as soon as the date changes, while the app is running (including in the
        // background with location updates active), so a stationary day is recorded right away.
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                FileLogger.shared.log("TrackerManager: Calendar day changed.")
                self?.performDailyHeartbeat()
            }
        }
    }

    /// One-time cleanup and catch-up work, run once per launch.
    func runStartupMaintenance() async {
        dataPersister.migrateLocationNames()
        dataPersister.migrateUnknownToPending()
        dataPersister.checkDataIntegrity()
        dataPersister.purgeAllDuplicates()
        await resolvePendingEntries()
        performDailyHeartbeat()
    }

    func didUpdateLocation(_ location: CLLocation) {
        Task { await handleLocation(location) }
    }

    /// Geocodes a location and records it, or saves it as pending if geocoding fails.
    func handleLocation(_ location: CLLocation) async {
        guard isRecordingEnabled else { return }

        if let state = await geocoderService.reverseGeocode(location: location) {
            await engine.process(location: location, state: state)
            lastSyncTime = Date()
            statusMessage = state
        } else {
            recordPending(location)
        }
    }

    private func recordPending(_ location: CLLocation) {
        let dayKey = DayKey.make(for: location.timestamp)

        // Only reuse a pending entry from the same day. Moving an older one would erase that day.
        if let existing = dataPersister.fetchPendingLogs().first(where: { $0.effectiveDayKey == dayKey }) {
            existing.latitude = location.coordinate.latitude
            existing.longitude = location.coordinate.longitude
            existing.date = location.timestamp
            dataPersister.save()
        } else {
            dataPersister.insertEntry(
                date: location.timestamp,
                locationName: Constants.pendingName,
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude,
                isPending: true,
                status: Constants.pending
            )
        }
        statusMessage = "Location Saved - Resolving"
    }

    func didUpdateMotion(_ stationary: Bool) {
        // Arriving somewhere (moving -> stationary) is a good moment for a fresh fix.
        if stationary && !isStationary {
            recordCurrentLocation()
        }
        isStationary = stationary
    }

    func didFailWithError(_ error: Error) {
        let denied = (error as? CLError)?.code == .denied
        statusMessage = denied ? "Location Access Denied" : "GPS Status: Limited accuracy"
    }

    /// Requests a single fresh location fix.
    func recordCurrentLocation() {
        guard isRecordingEnabled else { return }
        FileLogger.shared.log("TrackerManager: Requesting a location fix.")
        locationProvider.requestLocation()
    }

    func performDailyHeartbeat() {
        let todaysEntries = dataPersister.fetchEntries(for: Date())
        if todaysEntries.isEmpty {
            FileLogger.shared.log("TrackerManager: Heartbeat - no entries for today. Recording now.")
            recordCurrentLocation()
        } else {
            FileLogger.shared.log("TrackerManager: Heartbeat - \(todaysEntries.count) entries for today.")
        }
    }

    func updateAccuracyForState(isForeground: Bool) {
        guard isRecordingEnabled else { return }
        locationProvider.updateAccuracyForState(isForeground: isForeground)
    }

    func refreshLocationAsync() async {
        FileLogger.shared.log("TrackerManager: Refreshing location and resolving pending entries.")
        recordCurrentLocation()
        await resolvePendingEntries()
    }

    func resolvePendingEntries() async {
        let pending = dataPersister.fetchPendingLogs()
        guard !pending.isEmpty else { return }
        FileLogger.shared.log("TrackerManager: Found \(pending.count) pending entries to resolve.")

        var resolvedAny = false
        for log in pending {
            guard let lat = log.latitude, let lon = log.longitude else { continue }
            if let resolvedState = await geocoderService.reverseGeocode(location: CLLocation(latitude: lat, longitude: lon)) {
                log.locationName = resolvedState
                log.isPending = false
                log.status = Constants.verified
                resolvedAny = true
                FileLogger.shared.log("TrackerManager: Resolved pending entry to: \(resolvedState)")
            }
        }

        if resolvedAny {
            dataPersister.save()
            // A resolved entry may duplicate one already recorded for that day.
            dataPersister.purgeAllDuplicates()
        }
    }
}
