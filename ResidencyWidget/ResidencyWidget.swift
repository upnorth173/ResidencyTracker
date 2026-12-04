import WidgetKit
import SwiftUI

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> ResidencyEntry {
        ResidencyEntry(date: Date(), snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ResidencyEntry) -> ()) {
        let snapshot = context.isPreview ? .placeholder : ResidencySnapshot.load()
        completion(ResidencyEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ResidencyEntry>) -> ()) {
        // The app reloads timelines whenever counts change; refresh after midnight as a fallback.
        let entry = ResidencyEntry(date: Date(), snapshot: ResidencySnapshot.load())
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: Date())) ?? Date()
        completion(Timeline(entries: [entry], policy: .after(tomorrow)))
    }
}

struct ResidencyEntry: TimelineEntry {
    let date: Date
    let snapshot: ResidencySnapshot?
}

struct ResidencyWidgetEntryView: View {
    var entry: Provider.Entry
    @Environment(\.widgetFamily) private var family

    private var rowLimit: Int {
        switch family {
        case .systemSmall: 2
        case .systemMedium: 3
        default: 6
        }
    }

    var body: some View {
        if let snapshot = entry.snapshot, !snapshot.locations.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("\(String(snapshot.year)) Days")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                    Spacer()
                    if snapshot.missingDays > 0 {
                        Label("\(snapshot.missingDays)", systemImage: "calendar.badge.exclamationmark")
                            .font(.caption2.bold())
                            .foregroundStyle(.red)
                            .accessibilityLabel("\(snapshot.missingDays) days with no entry")
                    }
                }
                ForEach(snapshot.locations.prefix(rowLimit), id: \.name) { location in
                    LocationRow(location: location, isCompact: family == .systemSmall)
                }
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Image(systemName: "map")
                    .font(.title2)
                Text("Open Residency Tracker to start counting days.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct LocationRow: View {
    let location: ResidencySnapshot.Location
    let isCompact: Bool

    private var tint: Color {
        switch (location.isStayLimit, location.isMet) {
        case (false, true): .green
        case (true, true): .red
        default: .blue
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline) {
                Text(location.name)
                    .font(.subheadline.bold())
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(location.days)")
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .monospacedDigit()
            }
            ProgressView(value: location.progress)
                .tint(tint)
            if !isCompact {
                Text(location.statusText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(location.name): \(location.days) of \(location.requiredDays) days. \(location.statusText).")
    }
}

struct ResidencyWidget: Widget {
    let kind: String = "ResidencyWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: Provider()) { entry in
            ResidencyWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Residency Days")
        .description("Days spent in each state or country this year.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

#Preview(as: .systemSmall) {
    ResidencyWidget()
} timeline: {
    ResidencyEntry(date: .now, snapshot: .placeholder)
    ResidencyEntry(date: .now, snapshot: nil)
}
