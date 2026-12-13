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
    /// The fix currently being reverse-geocoded, so fixes from the same spot arriving meanwhile are dropped.
    private var geocodingLocation: CLLocation?
    /// When a fix was last requested because the phone came to a stop (see `didUpdateMotion`).
    private var lastArrivalFixDate: Date = .distantPast
    private let arrivalFixInterval: TimeInterval = 10 * 60

    /// Location permission as last reported by the provider.
    private(set) var authorization: LocationAuthorization
    /// Whether iOS lets the app run its scheduled background tasks. Updated when the app becomes active.
    var isBackgroundRefreshAvailable = true
    /// Called after a new entry is recorded or pending entries are resolved, e.g. to check alerts or refresh the widget.
    var onEntriesChanged: (() -> Void)?
    /// A store from before the app moved into its App Group container, to recover missing entries from once.
    var legacyStoreURL: URL?

    init(locationProvider: LocationProvider, geocoderService: GeocoderService, dataPersister: DataPersister, isRecordingEnabled: Bool? = nil) {
        self.locationProvider = locationProvider
        self.geocoderService = geocoderService
        self.dataPersister = dataPersister
        self.engine = LocationEngine(dataPersister: dataPersister)
        let isRecordingEnabled = isRecordingEnabled ?? DeviceRole.isRecordingDevice
        self.isRecordingEnabled = isRecordingEnabled
        self.statusMessage = isRecordingEnabled ? String(localized: "Ready - Background Monitoring Active") : String(localized: "Viewing Synced Data")
        self.authorization = locationProvider.authorization

        self.locationProvider.delegate = self
        FileLogger.shared.log("TrackerManager: Initialized (recording \(isRecordingEnabled ? String(localized: "enabled") : String(localized: "disabled"))).")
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

    /// Shows the system location prompt, if the user hasn't been asked yet.
    func requestAuthorization() {
        guard isRecordingEnabled else { return }
        locationProvider.requestAuthorization()
    }

    /// Problems that stop days being recorded, most serious first. Empty when tracking is healthy.
    var healthIssues: [TrackingIssue] {
        guard isRecordingEnabled else { return [] }
        var issues: [TrackingIssue] = []
        switch authorization.status {
        case .notDetermined: issues.append(.permissionNotRequested)
        case .denied, .restricted: issues.append(.locationDenied)
        case .authorizedWhenInUse: issues.append(.whenInUseOnly)
        default: break
        }
        if authorization.isReducedAccuracy && authorization.status != .denied {
            issues.append(.reducedAccuracy)
        }
        if !isBackgroundRefreshAvailable {
            issues.append(.backgroundRefreshOff)
        }
        return issues
    }

    /// One-time cleanup and catch-up work, run once per launch.
    /// Only the recording device changes data here; viewers just display what syncs from it,
    /// so two devices never rewrite or purge the same entries at once.
    func runStartupMaintenance() async {
        guard isRecordingEnabled else { return }
        dataPersister.migrateLocationNames()
        dataPersister.migrateLocationCodes()
        dataPersister.migrateUnknownToPending()
        // Fix legacy entries' days before anything compares days, then recover entries lost to the
        // old time-zone-dependent duplicate check from the pre-App Group store.
        dataPersister.backfillDayKeys()
        if let legacyStoreURL {
            LegacyStoreRecovery.recover(from: legacyStoreURL, into: dataPersister)
        }
        dataPersister.checkDataIntegrity()
        dataPersister.purgeAllDuplicates()
        await resolvePendingEntries()
        performDailyHeartbeat()
    }

    func didUpdateLocation(_ location: CLLocation, source: EntrySource) {
        Task { await handleLocation(location, source: source) }
    }

    func didChangeAuthorization(_ authorization: LocationAuthorization) {
        self.authorization = authorization
        if authorization.status == .authorizedAlways || authorization.status == .authorizedWhenInUse {
            performDailyHeartbeat()
        }
    }

    /// Geocodes a location and records it, or saves it as pending if geocoding fails.
    func handleLocation(_ location: CLLocation, source: EntrySource = .location) async {
        guard isRecordingEnabled else { return }
        // Visits are rare and may date a different day, so only routine updates are thinned out.
        if source == .location && engine.isRedundant(location, inFlight: geocodingLocation) { return }

        geocodingLocation = location
        let resolved = await geocoderService.reverseGeocode(location: location)
        if geocodingLocation === location { geocodingLocation = nil }

        if let state = resolved {
            if engine.process(location: location, state: state, source: source) {
                onEntriesChanged?()
            }
            lastSyncTime = Date()
            statusMessage = state
        } else {
            recordPending(location, source: source)
        }
    }

    private func recordPending(_ location: CLLocation, source: EntrySource) {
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
                status: Constants.pending,
                source: source
            )
        }
        statusMessage = String(localized: "Location Saved - Resolving")
    }

    func didUpdateMotion(_ stationary: Bool, now: Date) {
        // Arriving somewhere (moving -> stationary) is a good moment for a fresh fix, but stop-and-go
        // driving arrives every few minutes, so at most one such fix is requested per interval.
        if stationary && !isStationary && now.timeIntervalSince(lastArrivalFixDate) >= arrivalFixInterval {
            lastArrivalFixDate = now
            recordCurrentLocation()
        }
        isStationary = stationary
    }

    func didUpdateMotion(_ stationary: Bool) {
        didUpdateMotion(stationary, now: Date())
    }

    func didFailWithError(_ error: Error) {
        let denied = (error as? CLError)?.code == .denied
        statusMessage = denied ? String(localized: "Location Access Denied") : String(localized: "GPS Status: Limited accuracy")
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
                log.locationCode = LocationKey.code(forName: resolvedState)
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
            onEntriesChanged?()
        }
    }
}

/// Something that prevents residency days being recorded reliably.
enum TrackingIssue: String, Identifiable {
    case permissionNotRequested
    case locationDenied
    case whenInUseOnly
    case reducedAccuracy
    case backgroundRefreshOff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .permissionNotRequested: String(localized: "Location access not set up")
        case .locationDenied: String(localized: "Location access is off")
        case .whenInUseOnly: String(localized: "Background tracking is off")
        case .reducedAccuracy: String(localized: "Precise Location is off")
        case .backgroundRefreshOff: String(localized: "Background App Refresh is off")
        }
    }

    var message: String {
        switch self {
        case .permissionNotRequested: String(localized: "Allow location access so the app can record which state or country you're in each day.")
        case .locationDenied: String(localized: "No days are being recorded. Turn on location access in Settings.")
        case .whenInUseOnly: String(localized: "Days are only recorded while the app is open. Choose \"Always\" in Settings.")
        case .reducedAccuracy: String(localized: "Approximate locations are too coarse to tell states apart, so they're ignored. Turn on Precise Location in Settings.")
        case .backgroundRefreshOff: String(localized: "Daily check-ins can't run in the background, so quiet days may be missed. Turn it on in Settings.")
        }
    }

    /// True when the fix is the system permission prompt rather than the Settings app.
    var canRequestInApp: Bool {
        self == .permissionNotRequested
    }
}
