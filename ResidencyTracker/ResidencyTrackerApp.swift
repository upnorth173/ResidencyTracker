import SwiftUI
import SwiftData

@main
struct ResidencyTrackerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    private let container: ModelContainer?
    private let trackerManager: TrackerManager?
    private let storeError: String?

    init() {
        do {
            let container: ModelContainer
            let locationProvider: LocationProvider
            let geocoder: GeocoderService
            if UITestSupport.isActive {
                container = try ModelStore.makeInMemoryContainer()
                UITestSupport.seed(container.mainContext)
                locationProvider = StubLocationProvider(authorization: LocationAuthorization(
                    status: UITestSupport.needsPermission ? .notDetermined : .authorizedAlways,
                    isReducedAccuracy: false
                ))
                geocoder = StubGeocoderService()
            } else {
                // Syncs through the iCloud container in the entitlements, migrating older stores first.
                container = try ModelStore.makeContainer()
                locationProvider = CoreLocationProvider()
                geocoder = AppleGeocoderService()
            }

            // The tracker shares the main context with the UI, so its writes autosave
            // and appear in @Query results immediately.
            let manager = TrackerManager(
                locationProvider: locationProvider,
                geocoderService: geocoder,
                dataPersister: SwiftDataPersister(modelContext: container.mainContext)
            )
            // With an App Group, SwiftData keeps the store in the group container; the one from
            // before that is still in the app's own container and may hold entries lost since.
            if !UITestSupport.isActive,
               container.configurations.first?.url.standardizedFileURL != LegacyStoreRecovery.defaultURL.standardizedFileURL {
                manager.legacyStoreURL = LegacyStoreRecovery.defaultURL
            }
            manager.onEntriesChanged = { [weak manager] in
                guard let manager else { return }
                Self.entriesDidChange(records: manager.dataPersister.fetchAllEntries())
            }
            self.container = container
            self.trackerManager = manager
            self.storeError = nil
            appDelegate.modelContainer = container
            appDelegate.trackerManager = manager
        } catch {
            // Don't crash (and risk the user's data) if the store can't be opened.
            FileLogger.shared.log("App: Failed to open data store: \(error)")
            self.container = nil
            self.trackerManager = nil
            self.storeError = error.localizedDescription
        }
    }

    /// Follow-up work whenever entries change: the widget and Shortcuts summary, and
    /// threshold alerts (recording device only).
    private static func entriesDidChange(records: [ResidencyTracker]) {
        // UI tests use sample data, which mustn't reach the widget or post notifications.
        guard !UITestSupport.isActive else { return }
        SnapshotPublisher.publish(records: records)
        if DeviceRole.isRecordingDevice {
            ThresholdAlertManager.shared.evaluate(records: records)
        }
    }

    var body: some Scene {
        WindowGroup {
            if let container, let trackerManager {
                ContentView()
                    .environment(trackerManager)
                    .modelContainer(container)
            } else {
                ContentUnavailableView(
                    "Unable to Open Data",
                    systemImage: "exclamationmark.triangle",
                    description: Text("Your residency data couldn't be loaded. Restart the app; if this keeps happening, update to the latest version.\n\n\(storeError ?? "")")
                )
            }
        }
        // Scene-based apps don't receive the app delegate's active/background callbacks.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                trackerManager?.isBackgroundRefreshAvailable = UIApplication.shared.backgroundRefreshStatus == .available
                trackerManager?.updateAccuracyForState(isForeground: true)
                trackerManager?.performDailyHeartbeat()
                // Synced or newly dated data may change today's counts.
                if !UITestSupport.isActive, let records = trackerManager?.dataPersister.fetchAllEntries() {
                    SnapshotPublisher.publish(records: records)
                }
            case .background:
                trackerManager?.updateAccuracyForState(isForeground: false)
                // Pick up manual edits made while the app was open.
                if let records = trackerManager?.dataPersister.fetchAllEntries() {
                    Self.entriesDidChange(records: records)
                }
            default:
                break
            }
        }
    }
}
