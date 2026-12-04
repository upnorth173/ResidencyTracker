import UIKit
import BackgroundTasks
import CoreLocation
import SwiftData

class AppDelegate: NSObject, UIApplicationDelegate {

    var modelContainer: ModelContainer?
    var trackerManager: TrackerManager?

    private enum TaskID {
        static let midnight = "com.residencytracker.midnight"
        static let backup = "com.residencytracker.backup"
        static let refresh = "com.residencytracker.refresh"
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        FileLogger.shared.log("LOG: App launched.")

        // Required for UIDevice.batteryLevel to report a real value (used for the low-battery cooldown).
        UIDevice.current.isBatteryMonitoringEnabled = true

        registerBackgroundTasks()
        EnergyReporter.shared.start()

        if let tracker = trackerManager {
            tracker.start()
            Task { await tracker.runStartupMaintenance() }
        }

        scheduleMidnightProcessing()
        scheduleBackupProcessing()
        scheduleRefreshProcessing()

        return true
    }

    // MARK: - Registration

    private func registerBackgroundTasks() {
        // Launch handlers run on the main queue so they can safely touch main-actor state.
        BGTaskScheduler.shared.register(forTaskWithIdentifier: TaskID.midnight, using: .main) { [weak self] task in
            MainActor.assumeIsolated { self?.handleMidnightProcessing(task: task) }
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: TaskID.backup, using: .main) { [weak self] task in
            MainActor.assumeIsolated { self?.handleBackupProcessing(task: task) }
        }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: TaskID.refresh, using: .main) { [weak self] task in
            MainActor.assumeIsolated { self?.handleRefreshProcessing(task: task) }
        }
    }

    /// Runs `work` for a background task and completes the task exactly once,
    /// whether the work finishes or the system expires the task first.
    private func run(_ task: BGTask, name: String, work: @escaping @MainActor () async -> Void) {
        FileLogger.shared.log("BG: \(name) task started.")
        let completion = BackgroundTaskCompletion(task: task)
        let job = Task { @MainActor in
            await work()
            FileLogger.shared.log("BG: \(name) task finished.")
            completion.complete(success: !Task.isCancelled)
        }
        task.expirationHandler = { @Sendable in
            FileLogger.shared.log("BG: \(name) task expired.")
            job.cancel()
            completion.complete(success: false)
        }
    }

    // MARK: - Refresh

    func scheduleRefreshProcessing() {
        guard DeviceRole.isRecordingDevice else { return }
        let request = BGAppRefreshTaskRequest(identifier: TaskID.refresh)

        // Adaptive schedule: if the last record is recent (last 4 hours), wait 1 hour. Otherwise, wait 15 mins.
        let interval: TimeInterval
        if let date = trackerManager?.dataPersister.fetchMostRecentEntry()?.date, date.timeIntervalSinceNow > -4 * 60 * 60 {
            interval = 60 * 60
        } else {
            interval = 15 * 60
        }

        request.earliestBeginDate = Date(timeIntervalSinceNow: interval)
        submit(request, name: "refresh")
    }

    private func handleRefreshProcessing(task: BGTask) {
        scheduleRefreshProcessing()
        run(task, name: "Refresh") { [weak self] in
            guard let tracker = self?.trackerManager else { return }
            tracker.performDailyHeartbeat()
            await tracker.refreshLocationAsync()
            // Give the requested fix time to arrive before the app is suspended again.
            try? await Task.sleep(for: .seconds(15))
        }
    }

    // MARK: - Backup

    func scheduleBackupProcessing() {
        let request = BGProcessingTaskRequest(identifier: TaskID.backup)
        request.requiresNetworkConnectivity = false
        request.requiresExternalPower = false
        request.earliestBeginDate = Date(timeIntervalSinceNow: 24 * 60 * 60)
        submit(request, name: "backup")
    }

    private func handleBackupProcessing(task: BGTask) {
        scheduleBackupProcessing()
        run(task, name: "Backup") { [weak self] in
            guard let persister = self?.trackerManager?.dataPersister else { return }
            await BackupManager.shared.performAutoBackup(records: persister.fetchAllEntries(), evidence: persister.fetchAllEvidence())
        }
    }

    // MARK: - Midnight

    /// Requests a fix shortly after midnight so a new day gets an entry even when you haven't moved.
    /// iOS treats `earliestBeginDate` as a lower bound, so this may run later (often while charging).
    /// The app-launch and foreground heartbeats cover the same gap when it does.
    func scheduleMidnightProcessing() {
        guard DeviceRole.isRecordingDevice else { return }
        let request = BGProcessingTaskRequest(identifier: TaskID.midnight)
        request.requiresExternalPower = false
        request.requiresNetworkConnectivity = false

        let calendar = Calendar.current
        let now = Date()
        let tonight = calendar.date(bySettingHour: 0, minute: 15, second: 0, of: now) ?? now
        request.earliestBeginDate = tonight > now ? tonight : calendar.date(byAdding: .day, value: 1, to: tonight)
        submit(request, name: "midnight")
    }

    private func handleMidnightProcessing(task: BGTask) {
        scheduleMidnightProcessing()
        run(task, name: "Midnight") { [weak self] in
            guard let tracker = self?.trackerManager else { return }
            tracker.performDailyHeartbeat()
            await tracker.resolvePendingEntries()
            try? await Task.sleep(for: .seconds(30))
        }
    }

    private func submit(_ request: BGTaskRequest, name: String) {
        let earliest = request.earliestBeginDate?.description ?? "now"
        BGTaskScheduler.shared.submitTaskRequest(request) { error in
            if let error {
                FileLogger.shared.log("BG: Could not schedule \(name) task: \(error.localizedDescription)")
            } else {
                FileLogger.shared.log("BG: Scheduled \(name) task for \(earliest).")
            }
        }
    }
}

/// Completes a background task at most once. Called from both the work and the
/// expiration handler, which may run on different threads.
nonisolated final class BackgroundTaskCompletion: @unchecked Sendable {
    private let task: BGTask
    private let lock = NSLock()
    private var isCompleted = false

    init(task: BGTask) {
        self.task = task
    }

    func complete(success: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard !isCompleted else { return }
        isCompleted = true
        task.setTaskCompleted(success: success)
    }
}
