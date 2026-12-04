import SwiftUI
import SwiftData
import MapKit

struct ActivityHistoryView: View {
    @Binding var isExpanded: Bool
    let logs: [ResidencyTracker]

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            DisclosureHeader(title: "Recent Travel Activity", systemImage: "arrow.up.right.circle.fill", isExpanded: $isExpanded)
            if isExpanded {
                VStack(spacing: 12) {
                    if logs.isEmpty {
                        Text("No activity").font(.caption).padding()
                    } else {
                        ForEach(logs.prefix(7), id: \.persistentModelID) { log in ActivityCard(log: log) }
                        if logs.count > 7 {
                            NavigationLink(destination: HistoryDetailView(logs: logs)) {
                                Label("See all ^[\(logs.count) entry](inflect: true)", systemImage: "chevron.right.circle")
                                    .font(.subheadline)
                                    .padding()
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

struct ActivityCard: View {
    let log: ResidencyTracker

    var body: some View {
        NavigationLink(destination: LogDetailView(log: log)) {
            HStack(spacing: 16) {
                Image(systemName: log.entrySource == .manual ? "pencil.circle.fill" : "location.north.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.blue)
                    .frame(width: 44, height: 44)
                    .background(Color.blue.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(log.locationName ?? Constants.unknown)
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .foregroundStyle(.primary)
                    Text((log.date ?? Date.distantPast).formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding()
            .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

struct HistoryDetailView: View {
    let logs: [ResidencyTracker]

    var body: some View {
        List(logs, id: \.persistentModelID) { log in ActivityCard(log: log) }
            .navigationTitle("Full Activity History")
    }
}

struct LogDetailView: View {
    let log: ResidencyTracker
    @State private var position: MapCameraPosition

    init(log: ResidencyTracker) {
        self.log = log
        _position = State(initialValue: .region(MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: log.latitude ?? 0.0, longitude: log.longitude ?? 0.0),
            span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05)
        )))
    }

    var body: some View {
        List {
            Section {
                Map(position: $position) {
                    Marker(log.locationName ?? Constants.unknown, coordinate: CLLocationCoordinate2D(latitude: log.latitude ?? 0.0, longitude: log.longitude ?? 0.0))
                }
                .frame(height: 300)
                .listRowInsets(EdgeInsets())
            }
            Section("Details") {
                LabeledContent("Location", value: log.locationName ?? Constants.unknown)
                LabeledContent("Recorded", value: log.formattedRecordedDateTime)
                LabeledContent("Coordinates", value: "\(String(format: "%.4f", log.latitude ?? 0.0)), \(String(format: "%.4f", log.longitude ?? 0.0))")
            }
            AuditTrailSection(log: log)
            EvidenceSection(dayKey: log.effectiveDayKey)
        }
        .navigationTitle("Log Detail")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// How an entry was created and whether it changed since, for the audit record.
struct AuditTrailSection: View {
    let log: ResidencyTracker

    var body: some View {
        Section("Audit Trail") {
            LabeledContent("Source", value: log.entrySource?.displayName ?? "Not recorded")
            if let created = log.createdAt {
                LabeledContent("Saved", value: created.formatted(date: .abbreviated, time: .shortened))
            }
            if let modified = log.modifiedAt {
                LabeledContent("Last edited", value: modified.formatted(date: .abbreviated, time: .shortened))
            }
            if let original = log.originalLocationName {
                LabeledContent("Originally recorded as", value: original)
            }
        }
    }
}
