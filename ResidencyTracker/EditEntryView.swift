import SwiftUI
import SwiftData

/// Edits are staged locally and only written to the entry on Save, so backing out discards them.
struct EditEntryView: View {
    let log: ResidencyTracker
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var locationName: String = ""
    @State private var date: Date = Date()
    @State private var latitudeString: String = ""
    @State private var longitudeString: String = ""
    @State private var showDeleteConfirmation: Bool = false
    @State private var validationMessage: String?

    /// US states, plus the entry's current name if it's something else (a country, "Pending", ...).
    private var locationOptions: [String] {
        let current = log.locationName ?? ""
        if current.isEmpty || USState.names.contains(current) {
            return USState.names
        }
        return [current] + USState.names
    }

    var body: some View {
        Form {
            Section("Details") {
                Picker("Location", selection: $locationName) {
                    ForEach(locationOptions, id: \.self) { Text($0).tag($0) }
                }
                DatePicker("Date", selection: $date, displayedComponents: .date)
            }

            Section("Coordinates") {
                TextField("Latitude", text: $latitudeString)
                    .keyboardType(.numbersAndPunctuation)
                TextField("Longitude", text: $longitudeString)
                    .keyboardType(.numbersAndPunctuation)
                if let validationMessage {
                    Text(validationMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            Button("Save", action: save)

            Button("Delete Entry", role: .destructive) {
                showDeleteConfirmation = true
            }
            .confirmationDialog("Are you sure?", isPresented: $showDeleteConfirmation, titleVisibility: .visible) {
                Button("Delete Entry", role: .destructive) {
                    modelContext.delete(log)
                    try? modelContext.save()
                    dismiss()
                }
            }
        }
        .navigationTitle("Edit Entry")
        .onAppear {
            locationName = log.locationName ?? ""
            date = log.date ?? Date()
            latitudeString = String(log.latitude ?? 0.0)
            longitudeString = String(log.longitude ?? 0.0)
        }
    }

    private func save() {
        let defaults = USState.coordinates(for: locationName)
        let latText = latitudeString.trimmingCharacters(in: .whitespaces)
        let lonText = longitudeString.trimmingCharacters(in: .whitespaces)

        let latitude = latText.isEmpty ? defaults?.lat : Double(latText)
        let longitude = lonText.isEmpty ? defaults?.lon : Double(lonText)
        guard let latitude, abs(latitude) <= 90, let longitude, abs(longitude) <= 180 else {
            validationMessage = "Enter a latitude between -90 and 90 and a longitude between -180 and 180."
            return
        }

        let locationChanged = locationName != log.locationName
        log.locationName = locationName
        log.latitude = latitude
        log.longitude = longitude

        if log.date.map({ !Calendar.current.isDate($0, inSameDayAs: date) }) ?? true {
            log.date = date
            log.dayKey = DayKey.make(for: date)
        }

        // Choosing a real place for a pending entry resolves it.
        if locationChanged && !Constants.isPlaceholder(locationName) {
            log.isPending = false
            log.status = Constants.verified
        }
        // Entries flagged for missing coordinates are fixed once real ones are entered.
        if log.status == Constants.error && !(latitude == 0 && longitude == 0) {
            log.status = Constants.verified
        }

        try? modelContext.save()
        dismiss()
    }
}
