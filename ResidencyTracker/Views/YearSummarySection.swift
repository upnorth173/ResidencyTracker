import SwiftUI
import SwiftData

/// Screens reachable from the dashboard. Destinations are built only when navigated to,
/// so expensive work (the calendar, per-location filtering) doesn't run on every dashboard update.
enum DashboardRoute: Hashable {
    case location(LocationStat, year: Int)
    case calendar(year: Int)
    case missingDays(year: Int)
    case tripPlanner
}

/// The selected year's stats, coverage and links. It has its own query, so it only recomputes
/// when entries change, not when the tracker's status line updates.
struct YearSummarySection: View {
    let year: Int
    @Query private var logs: [ResidencyTracker]

    var body: some View {
        let stats = ResidencyStats.compute(allRecords: logs, year: year)

        StatsView(stats: stats, year: year)

        if !logs.isEmpty {
            CoverageCard(gaps: ResidencyStats.gaps(from: ResidencyStats.missingDays(in: year, allRecords: logs)), year: year)

            HStack(spacing: 12) {
                DashboardLinkButton(title: "Year Calendar", systemImage: "calendar", route: .calendar(year: year))
                DashboardLinkButton(title: "Plan a Trip", systemImage: "airplane.departure", route: .tripPlanner)
            }
            .padding(.horizontal)
        }
    }
}

private struct DashboardLinkButton: View {
    let title: String
    let systemImage: String
    let route: DashboardRoute

    var body: some View {
        NavigationLink(value: route) {
            Label(title, systemImage: systemImage)
                .font(.subheadline.bold())
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}

/// Builds dashboard destinations on demand.
struct DashboardDestination: View {
    let route: DashboardRoute
    @Query private var logs: [ResidencyTracker]

    var body: some View {
        switch route {
        case .location(let stat, let year):
            StateDetailView(stat: stat, year: year, logs: logs.filter(stat.includes))
        case .calendar(let year):
            YearCalendarView(model: YearCalendarModel(year: year, allRecords: logs))
        case .missingDays(let year):
            MissingDaysView(gaps: ResidencyStats.gaps(from: ResidencyStats.missingDays(in: year, allRecords: logs)), year: year)
        case .tripPlanner:
            TripPlannerView()
        }
    }
}
