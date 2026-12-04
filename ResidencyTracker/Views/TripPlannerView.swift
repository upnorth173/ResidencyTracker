import SwiftUI
import SwiftData

/// "If I spend these days there, where does that leave me?"
struct TripPlannerView: View {
    @Query private var logs: [ResidencyTracker]

    @State private var location: String?
    @State private var startDate = Calendar.current.startOfDay(for: Date())
    @State private var endDate = Calendar.current.date(byAdding: .day, value: 6, to: Calendar.current.startOfDay(for: Date())) ?? Date()

    private var impacts: [TripImpact] {
        guard let location, startDate <= endDate else { return [] }
        return TripPlanner.simulate(allRecords: logs, location: location, start: startDate, end: endDate)
    }

    var body: some View {
        Form {
            Section {
                LocationPicker(title: "Destination", selection: $location)
                DatePicker("From", selection: $startDate, displayedComponents: .date)
                DatePicker("Through", selection: $endDate, in: startDate..., displayedComponents: .date)
            } footer: {
                Text("Days you've already recorded there aren't counted twice.")
            }

            if location != nil {
                ForEach(impacts) { impact in
                    Section(impact.after.name + (Set(impacts.map(\.year)).count > 1 ? " (\(impact.after.periodLabel))" : "")) {
                        LabeledContent("Now", value: String(localized: "\(impact.before?.ruleDays ?? 0) of \(impact.after.rule.requiredDays) days"))
                        LabeledContent("After trip", value: String(localized: "\(impact.after.ruleDays) of \(impact.after.rule.requiredDays) days"))
                        LabeledContent("Status", value: impact.after.statusText)
                        if impact.crossesThreshold {
                            Label(
                                impact.after.rule.kind == .stayLimit ? "This trip reaches the stay limit." : "This trip would meet the residency threshold.",
                                systemImage: "exclamationmark.triangle.fill"
                            )
                            .foregroundStyle(.orange)
                        }
                        Text(impact.after.rule.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Plan a Trip")
    }
}
