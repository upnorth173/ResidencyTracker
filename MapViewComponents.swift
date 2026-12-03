import SwiftUI
import MapKit
import QuickLook
import UniformTypeIdentifiers
import SwiftData

struct FullScreenMapView: View {
    let logs: [ResidencyTracker]
    @Environment(\.dismiss) var dismiss
    
    var body: some View {
        NavigationStack {
            SummaryMapView(logs: logs)
                .navigationTitle("Travel Map")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}

struct HeaderVisualView: View {
    let status: String
    let lastSync: Date?
    let isRecording: Bool
    let onPing: () -> Void
    
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [.blue, Color(red: 0.4, green: 0.3, blue: 0.9)], startPoint: .topLeading, endPoint: .bottomTrailing)
                .frame(height: 180)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            VStack(alignment: .leading, spacing: 6) {
                Text(isRecording ? "GPS TRACKER ACTIVE" : "SYNCED FROM IPHONE").font(.caption2.bold()).foregroundColor(.white.opacity(0.8))
                Text(status).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(.white)
                if let last = lastSync { Text("Last: \(last.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundColor(.white.opacity(0.7)) }
            }.padding(25)
            if isRecording {
                Button(action: onPing) { Image(systemName: "location.fill").padding(10).background(.white.opacity(0.2)).clipShape(Circle()).foregroundColor(.white) }
                    .accessibilityLabel("Refresh Location")
                    .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }.padding(.horizontal).shadow(color: .blue.opacity(0.25), radius: 15, x: 0, y: 8)
    }
}

struct ProfileView: View {
    @Binding var isExpanded: Bool
    @Binding var userName: String
    @Binding var userLocation: String
    
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button { withAnimation(.spring()) { isExpanded.toggle() } } label: { HStack { Label("Report Profile", systemImage: "person.badge.plus").font(.system(.headline, design: .rounded)); Spacer(); Image(systemName: "chevron.right").rotationEffect(.degrees(isExpanded ? 90 : 0)).foregroundStyle(.secondary) } }.buttonStyle(.plain).padding(.horizontal)
            if isExpanded { VStack(spacing: 12) { TextField("Full Name", text: $userName).textFieldStyle(.roundedBorder); TextField("City, State", text: $userLocation).textFieldStyle(.roundedBorder) }.padding(.horizontal) }
        }
    }
}

struct StatsView: View {
    let stats: [LocationStat]
    let logs: [ResidencyTracker]
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Residency Status").font(.system(.headline, design: .rounded)).padding(.leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    if stats.isEmpty {
                        RoundedRectangle(cornerRadius: 24).fill(.ultraThinMaterial).frame(width: 170, height: 140).overlay(Text("No logs found").font(.caption))
                    } else {
                        ForEach(stats) { stat in
                            NavigationLink(destination: StateDetailView(stateName: stat.name, logs: logs.filter { ResidencyStats.groupingKey($0.locationName) == ResidencyStats.groupingKey(stat.name) })) {
                                StatCard(stat: stat)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }.padding(.horizontal)
            }
        }
    }
}

struct StatCard: View {
    let stat: LocationStat
    var isMet: Bool { stat.isMet }
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { 
                Text(stat.name).font(.system(.caption, design: .rounded)).bold()
                Spacer()
                Image(systemName: isMet ? "checkmark.seal.fill" : "clock.fill").font(.caption) 
            }.foregroundColor(.white)
            
            Spacer()
            
            HStack(spacing: 8) {
                VStack(alignment: .leading) {
                    Text("\(stat.days)").font(.system(size: 20, weight: .black, design: .rounded))
                    Text("Days").font(.system(size: 8, weight: .bold))
                }
                VStack(alignment: .leading) {
                    Text("\(stat.uniqueDays)").font(.system(size: 20, weight: .black, design: .rounded))
                    Text("Unique").font(.system(size: 8, weight: .bold))
                }
            }.foregroundColor(.white)
            
            Text(isMet ? "Residency Met" : "\(Constants.residencyThreshold - stat.days) days to go").font(.system(size: 8, weight: .bold)).foregroundColor(.white.opacity(0.8)).textCase(.uppercase)
            ProgressView(value: Double(min(stat.days, Constants.residencyThreshold)), total: Double(Constants.residencyThreshold)).tint(.white).background(Color.white.opacity(0.3)).scaleEffect(y: 1.2).clipShape(Capsule())
        }.padding(14).frame(width: 140, height: 115).background(LinearGradient(colors: isMet ? [.green, Color(red: 0.1, green: 0.5, blue: 0.3)] : [.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)).cornerRadius(20).shadow(color: (isMet ? Color.green : Color.blue).opacity(0.3), radius: 6, x: 0, y: 3)
    }
}

struct ActivityHistoryView: View {
    @Binding var isExpanded: Bool
    let logs: [ResidencyTracker]
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button { withAnimation(.spring()) { isExpanded.toggle() } } label: { HStack { Label("Recent Travel Activity", systemImage: "arrow.up.right.circle.fill").font(.system(.headline, design: .rounded)); Spacer(); Image(systemName: "chevron.right").rotationEffect(.degrees(isExpanded ? 90 : 0)).foregroundStyle(.secondary) } }.buttonStyle(.plain).padding(.horizontal)
            if isExpanded {
                VStack(spacing: 12) {
                    if logs.isEmpty { 
                        Text("No activity").font(.caption).padding() 
                    } else { 
                        ForEach(logs.prefix(7), id: \.persistentModelID) { log in ActivityCard(log: log) }
                        if logs.count > 7 {
                            NavigationLink(destination: HistoryDetailView(logs: logs)) {
                                Label("See all \(logs.count) entries", systemImage: "chevron.right.circle")
                                    .font(.subheadline)
                                    .padding()
                            }
                        }
                    }
                }.padding(.horizontal)
            }
        }
    }
}

struct ActivityCard: View {
    let log: ResidencyTracker
    var body: some View {
        NavigationLink(destination: LogDetailView(log: log)) {
            HStack(spacing: 16) {
                ZStack { RoundedRectangle(cornerRadius: 12).fill(Color.blue.opacity(0.1)).frame(width: 44, height: 44); Image(systemName: "location.north.circle.fill").foregroundColor(.blue).font(.title3) }
                VStack(alignment: .leading, spacing: 2) { Text(log.locationName ?? "Unknown").font(.system(.subheadline, design: .rounded)).bold().foregroundColor(.primary); Text((log.date ?? Date.distantPast).formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundColor(.secondary) }
                Spacer(); Image(systemName: "chevron.right").font(.caption2).foregroundColor(.secondary.opacity(0.5))
            }.padding().background(Color(UIColor.secondarySystemGroupedBackground)).cornerRadius(18)
        }.buttonStyle(.plain)
    }
}

struct AdvancedToolsView: View {
    @Environment(\.modelContext) private var modelContext
    @Binding var isExpanded: Bool

    @State private var isEditingEntry = false
    @State private var isImportingDocument = false
    @State private var restoreMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Button { withAnimation(.spring()) { isExpanded.toggle() } } label: {
                HStack {
                    Label("Advanced Tools", systemImage: "wrench.adjustable.fill").font(.system(.headline, design: .rounded))
                    Spacer()
                    Image(systemName: "chevron.right").rotationEffect(.degrees(isExpanded ? 90 : 0)).foregroundStyle(.secondary)
                }
            }.buttonStyle(.plain).padding(.horizontal).padding(.top, 10)
            if isExpanded {
                HStack(spacing: 12) {
                    Button { isImportingDocument = true } label: {
                        Label("Restore", systemImage: "arrow.up.doc")
                            .font(.subheadline.bold())
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Color.orange.opacity(0.1))
                            .cornerRadius(12)
                    }

                    Button { isEditingEntry = true } label: {
                        Label("Manage", systemImage: "pencil.circle.fill")
                            .font(.subheadline.bold())
                            .padding()
                            .frame(maxWidth: .infinity)
                            .background(Color.purple.opacity(0.1))
                            .cornerRadius(12)
                    }
                }.padding(.horizontal)
            }
        }
        // Attached outside the conditional so collapsing the section can't dismiss them.
        .fileImporter(isPresented: $isImportingDocument, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let gotAccess = url.startAccessingSecurityScopedResource()
                defer { if gotAccess { url.stopAccessingSecurityScopedResource() } }
                do {
                    let added = try BackupManager.shared.restore(from: url, persister: SwiftDataPersister(modelContext: modelContext))
                    restoreMessage = "Restore complete. \(added) entries added; entries already present were kept."
                } catch {
                    restoreMessage = error.localizedDescription
                }
            case .failure(let error):
                restoreMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $isEditingEntry) {
            ManageEntriesView()
        }
        .alert("Restore", isPresented: Binding(get: { restoreMessage != nil }, set: { if !$0 { restoreMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(restoreMessage ?? "")
        }
    }
}

struct SummaryMapView: View {
    let logs: [ResidencyTracker]
    @State private var selectedLog: ResidencyTracker?
    
    var body: some View {
        Map(selection: $selectedLog) {
            ForEach(logs.filter { $0.latitude != nil && $0.longitude != nil && !($0.latitude == 0 && $0.longitude == 0) }, id: \.persistentModelID) { log in
                Marker(log.locationName ?? "Unknown", coordinate: CLLocationCoordinate2D(latitude: log.latitude ?? 0.0, longitude: log.longitude ?? 0.0))
                    .tag(log)
            }
        }
        .mapControls {
            MapCompass()
            MapScaleView()
            MapUserLocationButton()
        }
    }
}

struct HistoryDetailView: View {
    let logs: [ResidencyTracker]
    var body: some View {
        List(logs, id: \.persistentModelID) { log in ActivityCard(log: log) }
            .navigationTitle("Full Activity History")
    }
}

struct StateDetailView: View {
    let stateName: String
    let logs: [ResidencyTracker]
    
    var body: some View {
        List(logs.sorted(by: { ($0.date ?? Date.distantPast) > ($1.date ?? Date.distantPast) }), id: \.persistentModelID) { log in
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text((log.date ?? Date.distantPast).formatted(date: .abbreviated, time: .omitted))
                        .font(.headline)
                    Spacer()
                    Text((log.date ?? Date.distantPast).formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Text("Coordinates: \(String(format: "%.4f", log.latitude ?? 0.0)), \(String(format: "%.4f", log.longitude ?? 0.0))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.vertical, 5)
        }
        .navigationTitle(stateName)
    }
}

struct LogDetailView: View {
    let log: ResidencyTracker
    @State private var position: MapCameraPosition
    
    init(log: ResidencyTracker) { 
        self.log = log
        _position = State(initialValue: .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: log.latitude ?? 0.0, longitude: log.longitude ?? 0.0), span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)))) 
    }
    
    var body: some View {
        List {
            Section { 
                Map(position: $position) { Marker(log.locationName ?? "Unknown", coordinate: CLLocationCoordinate2D(latitude: log.latitude ?? 0.0, longitude: log.longitude ?? 0.0)) }.frame(height: 300).listRowInsets(EdgeInsets()) 
            }
            Section("Details") { 
                LabeledContent("State", value: log.locationName ?? "Unknown")
                LabeledContent("Date", value: (log.date ?? Date()).formatted(date: .complete, time: .shortened))
                LabeledContent("Coordinates", value: "\(String(format: "%.4f", log.latitude ?? 0.0)), \(String(format: "%.4f", log.longitude ?? 0.0))")
            }
        }.navigationTitle("Log Detail").navigationBarTitleDisplayMode(.inline)
    }
}
