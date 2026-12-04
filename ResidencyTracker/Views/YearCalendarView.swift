import SwiftUI

/// A year at a glance: every day colored by where it was spent.
struct YearCalendarView: View {
    let model: YearCalendarModel
    @State private var selectedDay: CalendarDay?

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                CalendarLegend(items: model.legend)

                if let selectedDay {
                    SelectedDaySummary(day: selectedDay)
                }

                LazyVGrid(columns: columns, alignment: .leading, spacing: 20) {
                    ForEach(model.months) { month in
                        MonthGrid(month: month, selectedDay: $selectedDay)
                    }
                }
            }
            .padding()
        }
        .navigationTitle("\(String(model.year)) Calendar")
    }
}

private struct MonthGrid: View {
    let month: YearCalendarModel.Month
    @Binding var selectedDay: CalendarDay?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(month.name)
                .font(.subheadline.bold())
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(YearCalendarModel.weekdaySymbols().enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                ForEach(0..<month.leadingBlanks, id: \.self) { _ in
                    Color.clear.aspectRatio(1, contentMode: .fit)
                }
                ForEach(month.days) { day in
                    DayCell(day: day, isSelected: selectedDay == day)
                        .onTapGesture { selectedDay = (selectedDay == day) ? nil : day }
                        .accessibilityElement()
                        .accessibilityLabel(day.accessibilityDescription)
                        .accessibilityAddTraits(.isButton)
                }
            }
        }
    }
}

private struct DayCell: View {
    let day: CalendarDay
    let isSelected: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        ZStack {
            switch day.state {
            case .recorded(let slots):
                shape.fill(Color(slots[0].color))
                if slots.count > 1 {
                    // Lower-right triangle carries the second location.
                    LowerRightTriangle()
                        .fill(Color(slots[1].color))
                        .clipShape(shape)
                }
            case .pending:
                shape.strokeBorder(Color(CalendarPalette.other), lineWidth: 1)
            case .missing:
                shape.strokeBorder(Color(CalendarPalette.missing), lineWidth: 1.5)
            case .none:
                shape.fill(Color(CalendarPalette.empty))
            }
            if isSelected {
                shape.strokeBorder(Color.primary, lineWidth: 2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .contentShape(Rectangle())
    }
}

private struct LowerRightTriangle: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.closeSubpath()
        }
    }
}

private struct CalendarLegend: View {
    let items: [YearCalendarModel.LegendItem]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.name) { item in
                HStack(spacing: 8) {
                    Group {
                        if item.isOutline {
                            RoundedRectangle(cornerRadius: 3).strokeBorder(Color(item.color), lineWidth: 1.5)
                        } else {
                            RoundedRectangle(cornerRadius: 3).fill(Color(item.color))
                        }
                    }
                    .frame(width: 14, height: 14)
                    Text(item.name)
                        .font(.subheadline)
                }
            }
            Text("Split squares had more than one location. Tap a day for details.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SelectedDaySummary: View {
    let day: CalendarDay

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(day.date.formatted(date: .complete, time: .omitted))
                .font(.headline)
            Text(day.statusDescription)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
    }
}

private extension CalendarDay {
    var statusDescription: String {
        switch state {
        case .recorded: locations.joined(separator: ", ")
        case .pending: "Location not yet resolved"
        case .missing: "No entry"
        case .none: "Not tracked"
        }
    }

    var accessibilityDescription: String {
        "\(date.formatted(date: .abbreviated, time: .omitted)): \(statusDescription)"
    }
}
