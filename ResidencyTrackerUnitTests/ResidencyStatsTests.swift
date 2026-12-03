import Foundation
import SwiftData
import Testing
@testable import ResidencyTracker

@MainActor
struct ResidencyStatsTests {
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    @discardableResult
    private func add(_ name: String, _ date: Date, status: String = Constants.verified) -> ResidencyLog {
        let log = ResidencyLog(date: date, locationName: name, latitude: 1, longitude: 1, isPending: status == Constants.pending, status: status)
        store.context.insert(log)
        return log
    }

    @Test func countsDistinctDaysNotRecords() {
        add("California", .local(2024, 1, 1, 8))
        add("california", .local(2024, 1, 1, 20))
        add("California", .local(2024, 1, 2))

        let stats = ResidencyStats.compute(store.allEntries())

        #expect(stats.count == 1)
        #expect(stats.first?.name == "California")
        #expect(stats.first?.days == 2)
    }

    @Test func excludesPendingAndPlaceholders() {
        add("Nevada", .local(2024, 1, 1))
        add(Constants.pendingName, .local(2024, 1, 2), status: Constants.pending)
        add(Constants.unknown, .local(2024, 1, 3))
        add(Constants.locating, .local(2024, 1, 4))

        let stats = ResidencyStats.compute(store.allEntries())

        #expect(stats.map(\.name) == ["Nevada"])
    }

    @Test func uniqueDaysCountOnlySingleLocationDays() {
        add("California", .local(2024, 1, 1))
        add("California", .local(2024, 1, 2))
        add("Nevada", .local(2024, 1, 2))

        let stats = Dictionary(uniqueKeysWithValues: ResidencyStats.compute(store.allEntries()).map { ($0.name, $0) })

        #expect(stats["California"]?.days == 2)
        #expect(stats["California"]?.uniqueDays == 1)
        #expect(stats["Nevada"]?.days == 1)
        #expect(stats["Nevada"]?.uniqueDays == 0)
    }

    @Test func yearFilterUsesRecordedDay() {
        // Recorded on Dec 31 in the original time zone, even if the instant reads as Jan 1 locally.
        let log = add("Texas", .local(2025, 1, 1, 1))
        log.dayKey = "2024-12-31"

        #expect(ResidencyStats.records(store.allEntries(), inYear: 2024).count == 1)
        #expect(ResidencyStats.records(store.allEntries(), inYear: 2025).isEmpty)
    }

    @Test func thresholdMarksResidencyMet() {
        #expect(LocationStat(name: "A", days: Constants.residencyThreshold, uniqueDays: 0).isMet)
        #expect(!LocationStat(name: "A", days: Constants.residencyThreshold - 1, uniqueDays: 0).isMet)
    }
}

struct USStateTests {
    @Test(arguments: [
        ("Cupertino, CA", "California"),
        ("1 Main St, Austin, TX 78701", "Texas"),
        ("new york", "New York"),
        ("Washington, DC", "District of Columbia")
    ])
    func findsStateInAddress(address: String, expected: String) {
        #expect(USState.find(inAddress: address)?.name == expected)
    }

    @Test func returnsNilOutsideUS() {
        #expect(USState.find(inAddress: "Paris, France") == nil)
        #expect(USState.coordinates(for: "Canada") == nil)
    }

    @Test func dayKeyUsesGivenCalendar() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        // 2024-01-01 06:00 UTC is still Dec 31 in Los Angeles.
        let instant = Date(timeIntervalSince1970: 1_704_088_800)
        #expect(DayKey.make(for: instant, calendar: calendar) == "2023-12-31")
    }
}
