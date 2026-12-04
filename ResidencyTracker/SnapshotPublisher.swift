import AppIntents
import Foundation
import WidgetKit

/// Keeps the widget and Shortcuts summary in step with the store.
enum SnapshotPublisher {
    static func publish(records: [ResidencyTracker], today: Date = Date()) {
        let snapshot = makeSnapshot(records: records, today: today)
        guard snapshot != ResidencySnapshot.load() else { return }
        do {
            try snapshot.save()
            WidgetCenter.shared.reloadAllTimelines()
            ResidencyShortcuts.updateAppShortcutParameters()
        } catch {
            FileLogger.shared.log("Snapshot: Save failed: \(error.localizedDescription)")
        }
    }

    static func makeSnapshot(records: [ResidencyTracker], today: Date = Date()) -> ResidencySnapshot {
        let year = Calendar.current.component(.year, from: today)
        let stats = ResidencyStats.compute(allRecords: records, year: year, today: today)
        return ResidencySnapshot(
            // Midnight rather than now, so an unchanged summary compares equal and isn't rewritten.
            generatedAt: Calendar.current.startOfDay(for: today),
            year: year,
            locations: stats.map { stat in
                ResidencySnapshot.Location(
                    name: stat.name,
                    days: stat.ruleDays,
                    requiredDays: stat.rule.requiredDays,
                    periodLabel: stat.periodLabel,
                    statusText: stat.statusText,
                    isMet: stat.isMet,
                    isStayLimit: stat.rule.kind == .stayLimit,
                    key: stat.isGroup ? stat.name : stat.memberKeys.first
                )
            },
            missingDays: ResidencyStats.missingDays(in: year, allRecords: records, today: today).count
        )
    }
}
