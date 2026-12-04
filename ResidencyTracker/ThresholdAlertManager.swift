import Foundation
import UserNotifications

/// Sends a local notification as each location approaches or reaches its day threshold.
@MainActor
final class ThresholdAlertManager {
    static let shared = ThresholdAlertManager()

    /// `@AppStorage` key for the user's on/off setting.
    static let enabledKey = "thresholdAlertsEnabled"
    private static let sentKey = "thresholdAlertsSent"

    /// Days remaining at which to notify; 0 means the threshold was reached.
    static let milestones = [30, 14, 7, 0]

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        defaults.object(forKey: Self.enabledKey) as? Bool ?? true
    }

    @discardableResult
    func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// Checks this year's stats and posts any milestone not already announced.
    func evaluate(records: [ResidencyTracker], today: Date = Date()) {
        guard isEnabled else { return }
        for alert in pendingAlerts(records: records, today: today) {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
            FileLogger.shared.log("Alerts: Posted \(alert.id).")
        }
    }

    struct Alert: Equatable {
        let id: String
        let title: String
        let body: String
    }

    /// Alerts due now, recorded as sent. Only the closest milestone per location is returned,
    /// and the ones before it are marked sent too, so a backfill doesn't produce a burst of alerts.
    func pendingAlerts(records: [ResidencyTracker], today: Date = Date()) -> [Alert] {
        let year = Calendar.current.component(.year, from: today)
        var sent = Set(defaults.stringArray(forKey: Self.sentKey) ?? [])
        var alerts: [Alert] = []

        for stat in ResidencyStats.compute(allRecords: records, year: year, today: today) {
            guard let milestone = Self.milestones.last(where: { stat.daysRemaining <= $0 }) else { continue }
            // Keyed by the year the period starts, so a tax year spanning 1 January keeps the same id.
            let periodID = "\(stat.rule.periodStartYear(for: year, today: today))|\(stat.periodLabel)|\(stat.id)"
            let id = "\(periodID)|\(milestone)"
            guard !sent.contains(id) else { continue }

            for reached in Self.milestones where reached >= milestone {
                sent.insert("\(periodID)|\(reached)")
            }
            alerts.append(Alert(id: id, title: Self.title(for: stat), body: Self.body(for: stat)))
        }

        defaults.set(Array(sent), forKey: Self.sentKey)
        return alerts
    }

    private static func title(for stat: LocationStat) -> String {
        switch (stat.rule.kind, stat.isMet) {
        case (.residency, true): String(localized: "Residency threshold reached in \(stat.name)")
        case (.residency, false): localizedInflected("^[\(stat.daysRemaining) day](inflect: true) until the \(stat.name) threshold")
        case (.stayLimit, true): String(localized: "\(stat.name) stay limit reached")
        case (.stayLimit, false): localizedInflected("^[\(stat.daysRemaining) day](inflect: true) left in the \(stat.name)")
        }
    }

    private static func body(for stat: LocationStat) -> String {
        localizedInflected("You've spent ^[\(stat.ruleDays) day](inflect: true) in \(stat.name) (\(stat.periodLabel)). Rule: \(stat.rule.summary).")
    }
}
