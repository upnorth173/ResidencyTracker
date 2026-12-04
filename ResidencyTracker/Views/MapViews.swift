import SwiftUI
import SwiftData
import MapKit

struct SummaryMapView: View {
    let logs: [ResidencyTracker]
    @State private var selectedLog: ResidencyTracker?

    var body: some View {
        Map(selection: $selectedLog) {
            ForEach(logs.filter { $0.latitude != nil && $0.longitude != nil && !($0.latitude == 0 && $0.longitude == 0) }, id: \.persistentModelID) { log in
                Marker(log.locationName ?? Constants.unknown, coordinate: CLLocationCoordinate2D(latitude: log.latitude ?? 0.0, longitude: log.longitude ?? 0.0))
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
