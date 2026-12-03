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
            // Syncs through the iCloud container in the entitlements (CloudKit default: .automatic).
            let schema = Schema([ResidencyTracker.self])
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema)])

            // The tracker shares the main context with the UI, so its writes autosave
            // and appear in @Query results immediately.
            let manager = TrackerManager(
                locationProvider: CoreLocationProvider(),
                geocoderService: AppleGeocoderService(),
                dataPersister: SwiftDataPersister(modelContext: container.mainContext)
            )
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
                trackerManager?.updateAccuracyForState(isForeground: true)
                trackerManager?.performDailyHeartbeat()
            case .background:
                trackerManager?.updateAccuracyForState(isForeground: false)
            default:
                break
            }
        }
    }
}
