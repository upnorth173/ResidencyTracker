import SwiftUI
import MapKit
import QuickLook
import SwiftData

struct ContentView: View {
    @Environment(TrackerManager.self) private var trackerManager
    @Query(sort: \ResidencyTracker.date, order: .reverse) private var logs: [ResidencyTracker]

    @AppStorage("userName") private var userName: String = ""
    @AppStorage("userLocation") private var userLocation: String = ""

    @State private var pdfURL: URL?
    @State private var backupURL: URL?
    @State private var isExporting = false
    @State private var isShowingNoDataAlert = false
    @State private var selectedYear: Int = Calendar.current.component(.year, from: Date())
    @State private var isHistoryExpanded = false
    @State private var isMaintenanceExpanded = false
    @State private var isProfileExpanded = false
    @State private var isMapPresented = false
    @State private var isHealthViewPresented = false

    private let exporter = ExportManager()

    var body: some View {
        let filteredLogs = ResidencyStats.records(logs, inYear: selectedYear)

        NavigationStack {
            ScrollView {
                VStack(spacing: 25) {
                    HeaderVisualView(
                        status: trackerManager.statusMessage,
                        lastSync: trackerManager.lastSyncTime,
                        isRecording: trackerManager.isRecordingEnabled
                    ) {
                        Task { await trackerManager.refreshLocationAsync() }
                    }

                    ProfileView(isExpanded: $isProfileExpanded, userName: $userName, userLocation: $userLocation)

                    Picker("Year", selection: $selectedYear) {
                        ForEach(ResidencyStats.availableYears(logs), id: \.self) { year in Text(String(year)).tag(year) }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    StatsView(stats: ResidencyStats.compute(filteredLogs), logs: filteredLogs)
                    ActivityHistoryView(isExpanded: $isHistoryExpanded, logs: filteredLogs)

                    Button("System Health Diagnostics") { isHealthViewPresented = true }
                        .buttonStyle(.bordered)

                    AdvancedToolsView(isExpanded: $isMaintenanceExpanded)

                    if !filteredLogs.isEmpty {
                        Button { isMapPresented = true } label: {
                            SummaryMapView(logs: filteredLogs)
                                .frame(height: 250)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .padding(.horizontal)
                        }
                        .buttonStyle(.plain)
                    }

                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"))")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical)
                }
                .padding(.bottom, 30)
            }
            .background(Color(UIColor.systemGroupedBackground))
            .navigationTitle("Residency Tracker Audit")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            if let url = exporter.generatePDF(records: filteredLogs, forYear: selectedYear, name: userName, location: userLocation) {
                                pdfURL = url
                            } else {
                                isShowingNoDataAlert = true
                            }
                        } label: { Label("Export PDF", systemImage: "doc.text.magnifyingglass") }

                        Button {
                            backupURL = nil
                            isExporting = true
                        } label: { Label("Backup JSON", systemImage: "arrow.down.doc") }
                    } label: { Image(systemName: "square.and.arrow.up").font(.title2).foregroundStyle(.blue) }
                }
            }
        }
        .quickLookPreview($pdfURL)
        .alert("Nothing to Export", isPresented: $isShowingNoDataAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("There are no verified entries for \(String(selectedYear)).")
        }
        .fullScreenCover(isPresented: $isMapPresented) {
            FullScreenMapView(logs: filteredLogs)
        }
        .sheet(isPresented: $isHealthViewPresented) {
            NavigationStack {
                SystemHealthView()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { isHealthViewPresented = false } } }
            }
        }
        .sheet(isPresented: $isExporting) {
            BackupExportSheet(backupURL: backupURL) { isExporting = false }
                .task {
                    if backupURL == nil {
                        backupURL = await BackupManager.shared.exportData(records: logs)
                    }
                }
        }
    }
}

private struct BackupExportSheet: View {
    let backupURL: URL?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            if let url = backupURL {
                Text("Backup Ready")
                    .font(.headline)
                Text("Your data has been exported to a JSON file.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)

                ShareLink(item: url, preview: SharePreview("Residency Backup"))
                    .buttonStyle(.borderedProminent)
                    .padding()
            } else {
                ProgressView("Generating Backup...")
                    .controlSize(.large)
                Text("Please wait while we prepare your data export.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            Button("Close", action: onClose)
                .padding()
        }
        .padding()
    }
}
