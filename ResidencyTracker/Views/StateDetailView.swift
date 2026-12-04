import SwiftUI
import SwiftData

/// One location's (or group's) days, the rule it's measured against, and where the current pace leads.
struct StateDetailView: View {
    let stat: LocationStat
    let year: Int
    let logs: [ResidencyTracker]

    private var projectionText: String? {
        guard let projection = ResidencyStats.projection(for: stat, year: year) else { return nil }
        let required = stat.rule.requiredDays
        switch (projection, stat.rule.kind) {
        case (.reaches(let date), .stayLimit):
            return String(localized: "At your current pace you'll hit the \(required)-day limit on \(date.formatted(date: .long, time: .omitted)).")
        case (.reaches(let date), .residency):
            return String(localized: "At your current pace you'll reach \(required) days on \(date.formatted(date: .long, time: .omitted)).")
        case (.notThisPeriod, .stayLimit):
            return String(localized: "At your current pace you won't hit the \(required)-day limit in \(stat.periodLabel).")
        case (.notThisPeriod, .residency):
            return String(localized: "At your current pace you won't reach \(required) days in \(stat.periodLabel).")
        }
    }

    var body: some View {
        List {
            Section("Status") {
                LabeledContent("Days counted", value: "\(stat.ruleDays) of \(stat.rule.requiredDays)")
                LabeledContent("Period", value: stat.periodLabel)
                LabeledContent("Status", value: stat.statusText)
                Text(stat.rule.summary)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if let projectionText {
                    Label(projectionText, systemImage: "chart.line.uptrend.xyaxis")
                        .font(.subheadline)
                }
            }

            Section("Entries") {
                ForEach(logs.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }, id: \.persistentModelID) { log in
                    NavigationLink(destination: LogDetailView(log: log)) {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text((log.date ?? Date.distantPast).formatted(date: .abbreviated, time: .omitted))
                                    .font(.headline)
                                Spacer()
                                Text((log.date ?? Date.distantPast).formatted(date: .omitted, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            HStack {
                                if stat.isGroup {
                                    Text(log.locationName ?? Constants.unknown)
                                }
                                Text(log.entrySource?.shortName ?? "")
                                if log.wasEdited {
                                    Text("Edited")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 5)
                    }
                }
            }
        }
        .navigationTitle(stat.name)
    }
}
