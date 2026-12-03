import SwiftUI
import SwiftData

struct ManageEntriesView: View {
    @Environment(\.dismiss) var dismiss
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \ResidencyTracker.date, order: .reverse) var logs: [ResidencyTracker]

    private var entryManager: EntryManager {
        EntryManager(modelContext: modelContext)
    }

    @State private var addStartDate: Date = Date()
    @State private var addEndDate: Date = Date()
    @State private var addState: String? = nil
    @State private var addLat: String = ""
    @State private var addLon: String = ""

    @State private var editStartDate: Date = Date()
    @State private var editEndDate: Date = Date()
    @State private var filterState: String? = nil
    @State private var editName: String = ""
    @State private var editLat: String = ""
    @State private var editLon: String = ""

    @State private var isShowingDeleteDialog: Bool = false
    @State private var isShowingModifyDialog: Bool = false

    @State private var feedback: Feedback?

    private struct Feedback: Equatable {
        let message: String
        let isError: Bool
    }

    private func showFeedback(_ message: String, isError: Bool = false) {
        let newFeedback = Feedback(message: message, isError: isError)
        feedback = newFeedback
        Task {
            try? await Task.sleep(for: .seconds(3))
            if feedback == newFeedback { feedback = nil }
        }
    }

    /// Parses an optional coordinate field. Returns `.success(nil)` for an empty field.
    private func parseCoordinate(_ text: String, limit: Double, label: String) -> Result<Double?, ValidationError> {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return .success(nil) }
        guard let value = Double(trimmed), abs(value) <= limit else {
            return .failure(ValidationError(message: "\(label) must be a number between -\(Int(limit)) and \(Int(limit))."))
        }
        return .success(value)
    }

    private struct ValidationError: Error {
        let message: String
    }

    private func parseCoordinates(lat: String, lon: String) -> (lat: Double?, lon: Double?)? {
        switch (parseCoordinate(lat, limit: 90, label: "Latitude"), parseCoordinate(lon, limit: 180, label: "Longitude")) {
        case let (.success(latValue), .success(lonValue)):
            return (latValue, lonValue)
        case let (.failure(error), _), let (_, .failure(error)):
            showFeedback(error.message, isError: true)
            return nil
        }
    }

    private func validateRange(_ start: Date, _ end: Date) -> Bool {
        guard Calendar.current.startOfDay(for: start) <= Calendar.current.startOfDay(for: end) else {
            showFeedback("End date must be on or after the start date.", isError: true)
            return false
        }
        return true
    }

    private var statePicker: some View {
        ForEach(USState.names, id: \.self) { Text($0).tag($0 as String?) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if let feedback {
                    Text(feedback.message)
                        .font(.caption)
                        .foregroundStyle(feedback.isError ? .red : .green)
                        .padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                Section("Add Entries") {
                    DatePicker("Start Date", selection: $addStartDate, displayedComponents: .date)
                    DatePicker("End Date", selection: $addEndDate, displayedComponents: .date)
                    Picker("State", selection: $addState) {
                        Text("Select a state").tag(nil as String?)
                        statePicker
                    }
                    TextField("Latitude (Optional)", text: $addLat).keyboardType(.numbersAndPunctuation)
                    TextField("Longitude (Optional)", text: $addLon).keyboardType(.numbersAndPunctuation)
                    Button("Add Range") {
                        guard let state = addState else {
                            showFeedback("Please select a state.", isError: true)
                            return
                        }
                        guard validateRange(addStartDate, addEndDate),
                              let coordinates = parseCoordinates(lat: addLat, lon: addLon) else { return }
                        let added = entryManager.addEntries(startDate: addStartDate, endDate: addEndDate, locationName: state, lat: coordinates.lat, lon: coordinates.lon)
                        showFeedback("Added \(added) day(s) for \(state).")
                    }
                }

                Section("Modify/Delete Entries") {
                    DatePicker("Start Date", selection: $editStartDate, displayedComponents: .date)
                    DatePicker("End Date", selection: $editEndDate, displayedComponents: .date)
                    Picker("Filter State", selection: $filterState) {
                        Text("Select a state").tag(nil as String?)
                        statePicker
                    }
                    TextField("New Location Name (Optional)", text: $editName)
                    TextField("New Latitude (Optional)", text: $editLat).keyboardType(.numbersAndPunctuation)
                    TextField("New Longitude (Optional)", text: $editLon).keyboardType(.numbersAndPunctuation)

                    HStack {
                        Button("Modify Range") {
                            guard filterState != nil else {
                                showFeedback("Please select a state.", isError: true)
                                return
                            }
                            guard validateRange(editStartDate, editEndDate) else { return }
                            isShowingModifyDialog = true
                        }
                        .buttonStyle(.borderless)

                        Spacer()

                        Button("Delete Range", role: .destructive) {
                            guard filterState != nil else {
                                showFeedback("Please select a state.", isError: true)
                                return
                            }
                            guard validateRange(editStartDate, editEndDate) else { return }
                            isShowingDeleteDialog = true
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .confirmationDialog("Confirm Modification", isPresented: $isShowingModifyDialog, titleVisibility: .visible) {
                    Button("Modify Entries") {
                        guard let state = filterState,
                              let coordinates = parseCoordinates(lat: editLat, lon: editLon) else { return }
                        let newName = editName.trimmingCharacters(in: .whitespaces)
                        let count = entryManager.modifyEntries(startDate: editStartDate, endDate: editEndDate, state: state, newName: newName.isEmpty ? state : newName, newLat: coordinates.lat, newLon: coordinates.lon)
                        showFeedback("Modified \(count) entries for \(state).")
                    }
                }
                .confirmationDialog("Confirm Deletion", isPresented: $isShowingDeleteDialog, titleVisibility: .visible) {
                    Button("Delete Entries", role: .destructive) {
                        guard let state = filterState else { return }
                        let count = entryManager.deleteEntries(startDate: editStartDate, endDate: editEndDate, state: state)
                        showFeedback("Deleted \(count) entries for \(state).")
                    }
                }

                Section("Existing Entries") {
                    ForEach(logs, id: \.persistentModelID) { log in
                        NavigationLink(destination: EditEntryView(log: log)) {
                            Text("\((log.date ?? Date.distantPast).formatted(date: .abbreviated, time: .omitted)) - \(log.locationName ?? Constants.unknown)")
                        }
                    }
                }
            }
            .navigationTitle("Manage Entries")
            .toolbar { Button("Done") { dismiss() } }
        }
    }
}
