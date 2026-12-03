import SwiftUI
import SwiftData

struct SystemHealthView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(TrackerManager.self) private var trackerManager
    @Query(sort: \ResidencyTracker.date, order: .reverse) private var logs: [ResidencyTracker]
    @State private var backupURL: URL?
    @State private var recentLogLines: [String] = []
    @State private var isConfirmingPurge = false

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
                        Task { backupURL = await BackupManager.shared.exportData(records: logs) }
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
        }
        .refreshable {
            recentLogLines = FileLogger.shared.getRecentLogs(limit: 200)
        }
    }
}
