import Foundation
import MetricKit

/// One day of the app's resource use, as reported by MetricKit.
struct EnergyDay: Codable, Hashable, Identifiable {
    let start: Date
    let end: Date
    /// Seconds of CPU time.
    let cpuSeconds: Double
    /// Seconds spent in the background with location services running.
    let backgroundLocationSeconds: Double
    /// Seconds of location tracking at each accuracy, coarsest first.
    let locationSecondsByAccuracy: [String: Double]

    var id: Date { start }
}

/// Collects MetricKit's daily reports so battery cost can be judged from real use rather than guessed.
/// iOS delivers at most one report a day, for the previous 24 hours, once the app has run for a while.
@MainActor
final class EnergyReporter {
    static let shared = EnergyReporter()

    private static let storageKey = "energyReports"
    private static let retainedDays = 30

    private let manager = MetricManager()
    private var listener: Task<Void, Never>?
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func start() {
        guard listener == nil else { return }
        listener = Task { [weak self, manager] in
            for await report in manager.metricReports {
                self?.record(report)
            }
        }
    }

    /// Stored daily reports, newest first.
    var days: [EnergyDay] {
        guard let data = defaults.data(forKey: Self.storageKey),
              let days = try? JSONDecoder().decode([EnergyDay].self, from: data) else { return [] }
        return days.sorted { $0.start > $1.start }
    }

    private func record(_ report: MetricReport) {
        let entry = report.intervalEntries.fullDayEntry

        var cpu = 0.0
        var backgroundLocation = 0.0
        var byAccuracy: [String: Double] = [:]
        for result in entry.values {
            switch result {
            case .cpuTime(let metric):
                cpu = metric.value.converted(to: .seconds).value
            case .totalBackgroundLocationTime(let metric):
                backgroundLocation = metric.value.converted(to: .seconds).value
            case .locationActivityTime(let metric):
                byAccuracy = [
                    "3 km": metric.threeKilometers.converted(to: .seconds).value,
                    "1 km": metric.oneKilometer.converted(to: .seconds).value,
                    "100 m": metric.oneHundredMeter.converted(to: .seconds).value,
                    "10 m": metric.tenMeters.converted(to: .seconds).value,
                    "Best": metric.bestAccuracy.converted(to: .seconds).value + metric.bestAccuracyForNavigation.converted(to: .seconds).value,
                    "Reduced": metric.reducedAccuracy.converted(to: .seconds).value
                ]
            default:
                break
            }
        }

        let day = EnergyDay(start: report.timeRange.start, end: report.timeRange.end, cpuSeconds: cpu, backgroundLocationSeconds: backgroundLocation, locationSecondsByAccuracy: byAccuracy)
        let updated = ([day] + days.filter { $0.start != day.start }).prefix(Self.retainedDays)
        defaults.set(try? JSONEncoder().encode(Array(updated)), forKey: Self.storageKey)
        FileLogger.shared.log("Energy: CPU \(Int(cpu))s, background location \(Int(backgroundLocation / 60)) min for \(report.timeRange.start.formatted(date: .abbreviated, time: .omitted)).")
    }
}
