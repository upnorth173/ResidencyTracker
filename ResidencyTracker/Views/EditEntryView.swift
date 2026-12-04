import SwiftUI
import SwiftData

/// Edits are staged locally and only written to the entry on Save, so backing out discards them.
struct EditEntryView: View {
    let log: ResidencyTracker
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext

    @State private var locationName: String?
    @State private var date: Date = Date()
    @State private var latitudeString: String = ""
    @State private var longitudeString: String = ""
    @State private var showDeleteConfirmation: Bool = false
    @State private var validationMessage: String?
    /// Another entry already recording the edited day and location, awaiting the user's decision.
    @State private var conflict: ResidencyTracker?

    /// The entry's current name, offered first if it isn't a catalog location (e.g. "Pending").
    private var extraOptions: [String] {
        let current = log.locationName ?? ""
        return current.isEmpty || LocationCatalog.allNames.contains(current) ? [] : [current]
    }

    var body: some View {
        Form {
            Section("Details") {
                LocationPicker(title: "Location", selection: $locationName, extraOptions: extraOptions)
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

            AuditTrailSection(log: log)
            EvidenceSection(dayKey: log.effectiveDayKey)

            Button("Save", action: save)

            Button("Delete Entry", role: .destructive) {
                showDeleteConfirmation = true
            }
            .confirmationDialog(
                "Already Recorded",
                isPresented: Binding(get: { conflict != nil }, set: { if !$0 { conflict = nil } }),
                titleVisibility: .visible
            ) {
                Button("Merge Into Existing Entry", role: .destructive) {
                    // The day already counts for this location, so this entry is redundant.
                    modelContext.delete(log)
                    try? modelContext.save()
                    conflict = nil
                    dismiss()
                }
                Button("Keep Editing", role: .cancel) { conflict = nil }
            } message: {
                Text("\(conflict?.formattedRecordedDateTime ?? "That day") already has an entry for \(locationName ?? "this location"). Merging removes this entry and keeps the existing one.")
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
            locationName = log.locationName
            date = log.date ?? Date()
            latitudeString = String(log.latitude ?? 0.0)
            longitudeString = String(log.longitude ?? 0.0)
        }
    }

    private func save() {
        guard let locationName else {
            validationMessage = "Choose a location."
            return
        }
        // Countries have no default center; empty fields then save as 0, 0 (no coordinates).
        let defaults = LocationCatalog.coordinates(for: locationName)
        let latText = latitudeString.trimmingCharacters(in: .whitespaces)
        let lonText = longitudeString.trimmingCharacters(in: .whitespaces)

        let latitude = latText.isEmpty ? (defaults?.lat ?? 0) : Double(latText)
        let longitude = lonText.isEmpty ? (defaults?.lon ?? 0) : Double(lonText)
        guard let latitude, abs(latitude) <= 90, let longitude, abs(longitude) <= 180 else {
            validationMessage = "Enter a latitude between -90 and 90 and a longitude between -180 and 180."
            return
        }

        let locationChanged = locationName != log.locationName
        let dateChanged = log.date.map { !Calendar.current.isDate($0, inSameDayAs: date) } ?? true

        // Saving a second entry for the same day and location would be merged away silently at the
        // next launch, possibly discarding this edit, so let the user decide now.
        if locationChanged || dateChanged {
            let dayKey = dateChanged ? DayKey.make(for: date) : log.effectiveDayKey
            let key = LocationKey.key(forName: locationName)
            let existing = SwiftDataPersister(modelContext: modelContext).fetchEntries(forDayKey: dayKey)
            if let match = existing.first(where: { $0.persistentModelID != log.persistentModelID && $0.locationKey == key }) {
                conflict = match
                return
            }
        }

        if locationChanged || dateChanged || latitude != log.latitude || longitude != log.longitude {
            log.markEdited(newLocationName: locationName)
        }
        log.locationName = locationName
        log.latitude = latitude
        log.longitude = longitude

        if dateChanged {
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
