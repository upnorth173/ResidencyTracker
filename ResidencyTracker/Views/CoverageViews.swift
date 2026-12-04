import SwiftUI
import SwiftData

/// Dashboard summary of days with no entry, linking to the list of gaps.
struct CoverageCard: View {
    let gaps: [DayGap]
    let year: Int

    private var missingCount: Int { gaps.reduce(0) { $0 + $1.dayCount } }

    var body: some View {
        Group {
            if gaps.isEmpty {
                Label("Every tracked day has an entry", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(.green)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                NavigationLink(value: DashboardRoute.missingDays(year: year)) {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("^[\(missingCount) day](inflect: true) with no entry", systemImage: "calendar.badge.exclamationmark")
                                .font(.subheadline.bold())
                                .foregroundStyle(.red)
                            Text("An auditor will ask where you were. Tap to fill them in.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .padding()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        .padding(.horizontal)
        .accessibilityIdentifier("coverageCard")
    }
}

/// Runs of days with no entry, each of which can be filled with a manual entry.
struct MissingDaysView: View {
    let gaps: [DayGap]
    let year: Int
    @State private var gapToFill: DayGap?
    @State private var isSearchingPhotos = false

    var body: some View {
        List {
            Section {
                ForEach(gaps) { gap in
                    Button {
                        gapToFill = gap
                    } label: {
                        HStack {
                            Text(gap.formattedRange)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("^[\(gap.dayCount) day](inflect: true)")
                                .foregroundStyle(.secondary)
                            Text("Fill")
                                .foregroundStyle(.tint)
                        }
                    }
                    .accessibilityIdentifier("gapRow")
                }
            } footer: {
                Text("Days are counted from the later of 1 January and your first entry, through yesterday. Filled days are saved as manual entries and marked that way in the report.")
            }
        }
        .navigationTitle("Missing Days \(String(year))")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Find in Photos", systemImage: "photo.on.rectangle.angled") { isSearchingPhotos = true }
                    .disabled(gaps.isEmpty)
            }
        }
        .sheet(item: $gapToFill) { gap in
            FillGapView(gap: gap)
        }
        .sheet(isPresented: $isSearchingPhotos) {
            PhotoSuggestionsView(gaps: gaps)
        }
    }
}

private struct FillGapView: View {
    let gap: DayGap
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @State private var startDate: Date
    @State private var endDate: Date
    @State private var location: String?

    init(gap: DayGap) {
        self.gap = gap
        _startDate = State(initialValue: gap.start)
        _endDate = State(initialValue: gap.end)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("From", selection: $startDate, in: gap.start...gap.end, displayedComponents: .date)
                    DatePicker("Through", selection: $endDate, in: startDate...gap.end, displayedComponents: .date)
                    LocationPicker(title: "Location", selection: $location)
                } footer: {
                    Text("Only add days you can support with other records, such as receipts or travel bookings.")
                }
            }
            .navigationTitle("Fill Missing Days")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let location else { return }
                        EntryManager(modelContext: modelContext).addEntries(startDate: startDate, endDate: endDate, locationName: location, lat: nil, lon: nil)
                        dismiss()
                    }
                    .disabled(location == nil)
                }
            }
        }
    }
}

/// Suggests locations for missing days from photo dates and locations; the user confirms which to add.
private struct PhotoSuggestionsView: View {
    let gaps: [DayGap]
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    private enum Phase {
        case searching
        case noAccess
        case results([PhotoSuggestion])
    }

    @State private var phase = Phase.searching
    @State private var selected = Set<String>()

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .searching:
                    ProgressView("Looking through your photos…")
                case .noAccess:
                    ContentUnavailableView(
                        "No Photo Access",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("Allow access to photos in Settings to find where you were on missing days.")
                    )
                case .results(let suggestions) where suggestions.isEmpty:
                    ContentUnavailableView(
                        "No Matching Photos",
                        systemImage: "photo",
                        description: Text("None of your photos from these days have a location.")
                    )
                case .results(let suggestions):
                    List(suggestions) { suggestion in
                        Toggle(isOn: Binding(
                            get: { selected.contains(suggestion.id) },
                            set: { if $0 { selected.insert(suggestion.id) } else { selected.remove(suggestion.id) } }
                        )) {
                            VStack(alignment: .leading) {
                                Text(suggestion.locationName)
                                Text("\(suggestion.date.formatted(date: .abbreviated, time: .omitted)) · ^[\(suggestion.photoCount) photo](inflect: true)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Suggestions from Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if case .results(let suggestions) = phase, !suggestions.isEmpty {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add \(selected.count)") { add(suggestions.filter { selected.contains($0.id) }) }
                            .disabled(selected.isEmpty)
                    }
                }
            }
        }
        .task {
            let suggester = PhotoSuggester()
            guard await suggester.requestAccess() else {
                phase = .noAccess
                return
            }
            let suggestions = await suggester.suggestions(for: gaps)
            selected = Set(suggestions.map(\.id))
            phase = .results(suggestions)
        }
    }

    private func add(_ suggestions: [PhotoSuggestion]) {
        let persister = SwiftDataPersister(modelContext: modelContext)
        for suggestion in suggestions {
            persister.insertEntryIfUnique(
                date: suggestion.date,
                locationName: suggestion.locationName,
                latitude: suggestion.latitude,
                longitude: suggestion.longitude,
                source: .photos
            )
        }
        dismiss()
    }
}
