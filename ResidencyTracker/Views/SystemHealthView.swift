import SwiftUI
import SwiftData

struct SystemHealthView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TrackerManager.self) private var trackerManager
    @Query(sort: \ResidencyTracker.date, order: .reverse) private var logs: [ResidencyTracker]
    @State private var backupURL: URL?
    @State private var recentLogLines: [String] = []
    @State private var isConfirmingPurge = false
    @State private var autoBackups: [AutoBackupFile] = []

    var body: some View {
        let pendingCount = logs.filter { $0.status == Constants.pending }.count

        List {
            Section("Tracker Status") {
                Text(trackerManager.statusMessage)
                if let lastSync = trackerManager.lastSyncTime {
                    Text("Last Sync: \(lastSync.formatted(date: .abbreviated, time: .shortened))")
                } else {
                    Text("Last Sync: Never")
                }
                Text("Pending Entries: \(pendingCount)")
                    .foregroundStyle(pendingCount > 0 ? .orange : .green)

                if let url = backupURL {
                    ShareLink(item: url, preview: SharePreview("Residency Backup"))
                } else {
                    Button("Generate Backup") {
                        Task { backupURL = await BackupManager.shared.exportData(records: logs, evidence: SwiftDataPersister(modelContext: modelContext).fetchAllEvidence()) }
                    }
                }

                Button("Purge Duplicates", role: .destructive) {
                    isConfirmingPurge = true
                }
                .confirmationDialog("Remove duplicate entries?", isPresented: $isConfirmingPurge, titleVisibility: .visible) {
                    Button("Purge Duplicates", role: .destructive) {
                        SwiftDataPersister(modelContext: modelContext).purgeAllDuplicates()
                    }
                } message: {
                    Text("For each day, only the latest entry per location is kept.")
                }

                ShareLink(item: FileLogger.shared.getLogFileURL(), message: Text("Residency Tracker Logs")) {
                    Label("Share Logs", systemImage: "square.and.arrow.up")
                }
            }

            Section {
                if autoBackups.isEmpty {
                    Text("No automatic backups yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(autoBackups, id: \.url) { backup in
                        ShareLink(item: backup.url) {
                            LabeledContent(backup.date.formatted(date: .abbreviated, time: .omitted), value: localizedInflected("^[\(backup.entryCount) entry](inflect: true)"))
                        }
                    }
                }
            } header: {
                Text("Automatic Backups")
            } footer: {
                Text("A copy is saved daily and the last \(BackupManager.retainedBackupCount) are kept, plus the largest ever, so a sync problem can't overwrite your last good copy. Find them in Files › On My iPhone › ResidencyTracker › Backups.")
            }

            Section {
                let days = EnergyReporter.shared.days
                if days.isEmpty {
                    Text("No reports yet. iOS sends one a day, after the app has been in use for a while.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(days.prefix(7)) { day in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(day.start.formatted(date: .abbreviated, time: .omitted))
                                .font(.subheadline.bold())
                            Text("Background location \(Duration.seconds(day.backgroundLocationSeconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))) · CPU \(Duration.seconds(day.cpuSeconds).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                Text("Energy Use")
            } footer: {
                Text("Daily figures from MetricKit. Time at coarse accuracy (3 km) costs far less battery than GPS-level accuracy.")
            }

            Section {
                ForEach(ResidencyStats.availableYears(logs), id: \.self) { year in
                    let fingerprint = DataFingerprint(records: ResidencyStats.records(logs, inYear: year))
                    LabeledContent(String(year)) {
                        Text("\(fingerprint.short) · \(fingerprint.entryCount)")
                            .font(.system(.caption, design: .monospaced))
                    }
                }
            } header: {
                Text("Data Fingerprints")
            } footer: {
                Text("Each PDF report prints the fingerprint of its year. If it matches the one here, the report reflects your current data exactly.")
            }

            Section("Recent Log Activity") {
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        ForEach(Array(recentLogLines.enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(.caption2, design: .monospaced))
                        }
                    }
                }
                .frame(height: 200)
            }

            Section("Recent Data Entries") {
                ForEach(logs.prefix(10), id: \.persistentModelID) { log in
                    HStack {
                        Text(log.date?.formatted(date: .numeric, time: .shortened) ?? "Unknown Date")
                        Spacer()
                        Text(log.locationName ?? "Unknown Location")
                    }
                }
            }
        }
        .navigationTitle("System Health")
        .task {
            recentLogLines = FileLogger.shared.getRecentLogs(limit: 200)
            autoBackups = BackupManager.shared.autoBackups()
        }
        .refreshable {
            recentLogLines = FileLogger.shared.getRecentLogs(limit: 200)
        }
    }
}
