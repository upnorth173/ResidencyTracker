import SwiftUI

struct StatsView: View {
    let stats: [LocationStat]
    let year: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Residency Status")
                .font(.system(.headline, design: .rounded))
                .padding(.leading)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    if stats.isEmpty {
                        Text("No logs found")
                            .font(.caption)
                            .frame(width: 170, height: 140)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    } else {
                        ForEach(stats) { stat in
                            NavigationLink(value: DashboardRoute.location(stat, year: year)) {
                                StatCard(stat: stat)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

struct StatCard: View {
    let stat: LocationStat

    private var gradient: [Color] {
        switch (stat.rule.kind, stat.isMet) {
        case (.residency, true): [Color(red: 0.05, green: 0.45, blue: 0.2), Color(red: 0.05, green: 0.38, blue: 0.25)]
        case (.stayLimit, true): [Color(red: 0.7, green: 0.15, blue: 0.15), Color(red: 0.55, green: 0.1, blue: 0.2)]
        default: [Color(red: 0.1, green: 0.35, blue: 0.8), Color(red: 0.05, green: 0.4, blue: 0.6)]
        }
    }

    private var statusIcon: String {
        switch (stat.rule.kind, stat.isMet) {
        case (.residency, true): "checkmark.seal.fill"
        case (.stayLimit, true): "exclamationmark.octagon.fill"
        default: "clock.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(stat.name)
                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                    .lineLimit(2)
                Spacer(minLength: 4)
                Image(systemName: statusIcon)
                    .font(.caption)
                    .accessibilityHidden(true)
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading) {
                    Text("\(stat.ruleDays)")
                        .font(.system(.title2, design: .rounded, weight: .black))
                    Text(stat.rule.period == .calendarYear ? "Days" : "Days (\(stat.periodLabel))")
                        .font(.caption2.bold())
                }
                if !stat.isGroup {
                    VStack(alignment: .leading) {
                        Text("\(stat.uniqueDays)")
                            .font(.system(.title2, design: .rounded, weight: .black))
                        Text("Unique")
                            .font(.caption2.bold())
                    }
                }
            }

            Text(stat.statusText)
                .font(.caption2.bold())
                .textCase(.uppercase)
            ProgressView(value: Double(min(stat.ruleDays, stat.rule.requiredDays)), total: Double(stat.rule.requiredDays))
                .tint(.white)
                .background(Color.white.opacity(0.3))
                .clipShape(Capsule())
                .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(minWidth: 150, maxWidth: 220, minHeight: 130, alignment: .topLeading)
        .background(LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: gradient[0].opacity(0.3), radius: 6, x: 0, y: 3)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(stat.name): \(stat.ruleDays) of \(stat.rule.requiredDays) days, \(stat.periodLabel). \(stat.statusText).")
        .accessibilityAddTraits(.isButton)
    }
}
