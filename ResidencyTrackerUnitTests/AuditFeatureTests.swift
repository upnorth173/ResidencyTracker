import Foundation
import PDFKit
import SwiftData
import Testing
@testable import ResidencyTracker

@MainActor
struct RulesAndCoverageTests {
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func addDays(_ name: String, from start: Date, count: Int) {
        for offset in 0..<count {
            let date = Calendar.current.date(byAdding: .day, value: offset, to: start)!
            store.context.insert(ResidencyLog(date: date, locationName: name, latitude: 1, longitude: 1))
        }
    }

    @Test func newYorkRequiresMoreThan183Days() {
        let rule = ResidencyRule.rule(for: "New York")
        #expect(!rule.isMet(days: 183))
        #expect(rule.isMet(days: 184))
        #expect(ResidencyRule.rule(for: "California").isMet(days: 183))
    }

    @Test func ukCountsTheTaxYear() throws {
        let uk = try #require(Locale.current.localizedString(forRegionCode: "GB"))
        addDays(uk, from: .local(2024, 3, 30), count: 14)   // 30 Mar – 12 Apr 2024

        let stat = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2024, today: .local(2024, 12, 31)).first { $0.name == uk })

        #expect(stat.days == 14)          // calendar year
        #expect(stat.ruleDays == 7)       // 6–12 April fall in the 2024–25 tax year
        #expect(stat.periodLabel == "2024–25 tax year")
    }

    @Test func schengenDaysCountTogether() throws {
        let france = try #require(Locale.current.localizedString(forRegionCode: "FR"))
        let italy = try #require(Locale.current.localizedString(forRegionCode: "IT"))
        addDays(france, from: .local(2024, 6, 1), count: 50)
        addDays(italy, from: .local(2024, 7, 21), count: 45)

        let stats = ResidencyStats.compute(allRecords: store.allEntries(), year: 2024, today: .local(2024, 9, 1))
        let schengen = try #require(stats.first { $0.name == "Schengen Area" })

        // 50 days in France plus Italy from 21 July through "today" (1 September), 43 days.
        #expect(schengen.ruleDays == 93)
        #expect(schengen.isMet)
        #expect(schengen.statusText == "Limit reached")
    }

    @Test func currentYearUsesTheTaxYearInProgress() throws {
        let uk = try #require(Locale.current.localizedString(forRegionCode: "GB"))
        addDays(uk, from: .local(2024, 4, 6), count: 175)   // 6 Apr – 27 Sep 2024

        // In February 2025 the 2024–25 tax year is still under way, not the 2025–26 one.
        let today = Date.local(2025, 2, 1)
        let stat = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2025, today: today).first { $0.name == uk })
        #expect(stat.ruleDays == 175)
        #expect(stat.periodLabel == "2024–25 tax year")

        let defaults = try #require(UserDefaults(suiteName: "alerts-\(UUID())"))
        let alerts = ThresholdAlertManager(defaults: defaults).pendingAlerts(records: store.allEntries(), today: today)
        #expect(alerts.map(\.id) == ["2024|2024–25 tax year|\(uk)|14"])
    }

    @Test func ukCountsOnlyDaysEndingInTheUK() throws {
        let uk = try #require(Locale.current.localizedString(forRegionCode: "GB"))
        let france = try #require(Locale.current.localizedString(forRegionCode: "FR"))
        // Arrives in the UK in the evening: counts. Leaves for France the next afternoon: doesn't.
        store.context.insert(ResidencyLog(date: .local(2024, 5, 1, 9), locationName: france, latitude: 1, longitude: 1))
        store.context.insert(ResidencyLog(date: .local(2024, 5, 1, 18), locationName: uk, latitude: 1, longitude: 1))
        store.context.insert(ResidencyLog(date: .local(2024, 5, 2, 9), locationName: uk, latitude: 1, longitude: 1))
        store.context.insert(ResidencyLog(date: .local(2024, 5, 2, 15), locationName: france, latitude: 1, longitude: 1))

        let stats = ResidencyStats.compute(allRecords: store.allEntries(), year: 2024, today: .local(2024, 12, 31))
        let ukStat = try #require(stats.first { $0.name == uk })
        let franceStat = try #require(stats.first { $0.name == france })

        #expect(ukStat.days == 2)        // present on both days
        #expect(ukStat.ruleDays == 1)    // but at midnight only on 1 May
        #expect(franceStat.ruleDays == 2)  // other rules still count any presence
    }

    @Test func rollingResidencyUsesTheBusiestWindow() throws {
        let nz = try #require(Locale.current.localizedString(forRegionCode: "NZ"))
        addDays(nz, from: .local(2023, 7, 1), count: 190)   // 1 Jul 2023 – 6 Jan 2024

        // The 365 days ending today hold only 6 of them, but the window ending 6 Jan 2024 holds all 190.
        let stat = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2024, today: .local(2024, 12, 31)).first { $0.name == nz })

        #expect(stat.ruleDays == 190)
        #expect(stat.isMet)
        #expect(stat.periodLabel == "any 365-day period in 2024")
    }

    @Test func pastYearShowsAMidYearSchengenOverstay() throws {
        let france = try #require(Locale.current.localizedString(forRegionCode: "FR"))
        addDays(france, from: .local(2023, 3, 1), count: 100)

        let past = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2023, today: .local(2024, 6, 1)).first { $0.name == "Schengen Area" })
        #expect(past.ruleDays == 100)
        #expect(past.isMet)

        // For the current year, the stay limit is still measured over the 180 days ending today.
        let current = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2023, today: .local(2023, 12, 31)).first { $0.name == "Schengen Area" })
        #expect(current.ruleDays == 0)
    }

    @Test func dayNumbersCountCalendarDays() {
        #expect(DayKey.dayNumber("1970-01-01") == 0)
        #expect(DayKey.dayNumber("2024-03-01").map { $0 - (DayKey.dayNumber("2024-02-28") ?? 0) } == 2)
        #expect(DayKey.dayNumber("2025-01-01").map { $0 - (DayKey.dayNumber("2024-01-01") ?? 0) } == 366)
        #expect(DayKey.dayNumber("not a key") == nil)
    }

    @Test func projectionExtrapolatesCurrentPace() throws {
        // 100 of the first 100 days of 2024 in Oregon: on pace to reach 183 on day 183 (1 July).
        addDays("Oregon", from: .local(2024, 1, 1), count: 100)
        let stat = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2024, today: .local(2024, 4, 9)).first)

        #expect(ResidencyStats.projection(for: stat, year: 2024, today: .local(2024, 4, 9)) == .reaches(.local(2024, 7, 1, 0)))
    }

    @Test func projectionReportsWhenThresholdIsOutOfReach() throws {
        addDays("Oregon", from: .local(2024, 1, 1), count: 10)
        let stat = try #require(ResidencyStats.compute(allRecords: store.allEntries(), year: 2024, today: .local(2024, 6, 30)).first)

        #expect(ResidencyStats.projection(for: stat, year: 2024, today: .local(2024, 6, 30)) == .notThisPeriod)
    }

    @Test func missingDaysStartAtFirstEntryAndStopBeforeToday() {
        addDays("Utah", from: .local(2024, 3, 1), count: 3)    // 1–3 March
        addDays("Utah", from: .local(2024, 3, 6), count: 1)    // 6 March

        let missing = ResidencyStats.missingDays(in: 2024, allRecords: store.allEntries(), today: .local(2024, 3, 9))
        let gaps = ResidencyStats.gaps(from: missing)

        #expect(missing.map { DayKey.make(for: $0) } == ["2024-03-04", "2024-03-05", "2024-03-07", "2024-03-08"])
        #expect(gaps.map(\.dayCount) == [2, 2])
    }

    @Test func pendingDaysAreNotMissing() {
        addDays("Utah", from: .local(2024, 3, 1), count: 1)
        store.persister.insertEntry(date: .local(2024, 3, 2), locationName: Constants.pendingName, latitude: 1, longitude: 1, isPending: true, status: Constants.pending)

        #expect(ResidencyStats.missingDays(in: 2024, allRecords: store.allEntries(), today: .local(2024, 3, 3)).isEmpty)
    }

    @Test func calendarSplitsDaysWithTwoLocations() throws {
        addDays("Utah", from: .local(2024, 3, 1), count: 2)
        addDays("Idaho", from: .local(2024, 3, 2), count: 1)

        let model = YearCalendarModel(year: 2024, allRecords: store.allEntries(), today: .local(2024, 3, 3))
        let march = try #require(model.months.first { $0.month == 3 })

        #expect(march.days[0].state == .recorded([.series(0)]))
        #expect(march.days[1].state == .recorded([.series(0), .series(1)]))
        #expect(model.legend.map(\.name) == ["Utah", "Idaho"])
    }

    @Test func countryNamesResolveToRegionCodes() {
        #expect(Country.code(forName: "France") == "FR")
        #expect(Country.code(forName: "united kingdom") == "GB")
        #expect(!Country.names.contains { $0 == Locale.current.localizedString(forRegionCode: "US") })
    }
}

@MainActor
struct EntryManagerTests {
    let store: TestStore
    var manager: EntryManager { EntryManager(modelContext: store.context) }

    init() throws {
        store = try TestStore()
    }

    @Test func addRangeCreatesManualEntriesAndSkipsExistingDays() {
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 2), locationName: "Texas", latitude: 1, longitude: 1)

        let added = manager.addEntries(startDate: .local(2024, 5, 1), endDate: .local(2024, 5, 3), locationName: "Texas", lat: nil, lon: nil)

        #expect(added == 2)
        let manual = store.allEntries().filter { $0.entrySource == .manual }
        #expect(manual.count == 2)
        #expect(manual.allSatisfy { $0.latitude == USState.coordinates(for: "Texas")?.lat })
    }

    @Test func rangeSelectionUsesRecordedDayNotInstant() {
        // Recorded on 31 May where it was taken, even though the instant is 1 June locally.
        let log = ResidencyLog(date: .local(2024, 6, 1, 2), locationName: "Texas", latitude: 1, longitude: 1, dayKey: "2024-05-31")
        store.context.insert(log)

        #expect(manager.entries(from: .local(2024, 5, 31), to: .local(2024, 5, 31), state: "Texas").count == 1)
        #expect(manager.entries(from: .local(2024, 6, 1), to: .local(2024, 6, 1), state: "Texas").isEmpty)
    }

    @Test func modifyRecordsAuditTrail() throws {
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Texas", latitude: 1, longitude: 1)

        let count = manager.modifyEntries(startDate: .local(2024, 5, 1), endDate: .local(2024, 5, 1), state: "texas", newName: "Oklahoma", newLat: nil, newLon: nil)

        let entry = try #require(store.allEntries().first)
        #expect(count == 1)
        #expect(entry.locationName == "Oklahoma")
        #expect(entry.originalLocationName == "Texas")
        #expect(entry.modifiedAt != nil)
    }

    @Test func deleteRemovesOnlyMatchingLocation() {
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Texas", latitude: 1, longitude: 1)
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Utah", latitude: 1, longitude: 1)

        #expect(manager.deleteEntries(startDate: .local(2024, 5, 1), endDate: .local(2024, 5, 1), state: "Texas") == 1)
        #expect(store.allEntries().compactMap(\.locationName) == ["Utah"])
    }

    @Test func integrityCheckIgnoresManualEntriesWithoutCoordinates() throws {
        manager.addEntries(startDate: .local(2024, 5, 1), endDate: .local(2024, 5, 1), locationName: "France", lat: nil, lon: nil)

        store.persister.checkDataIntegrity()

        #expect(try #require(store.allEntries().first).status == Constants.verified)
    }
}

@MainActor
@Suite(.serialized)
struct AuditBackupTests {
    private func makeDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("Backups-\(UUID())", isDirectory: true)
    }

    @Test func legacyBackupEntriesAreMarkedRestored() throws {
        let store = try TestStore()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("legacy-\(UUID()).json")
        let json = #"{"logs":[{"date":"2024-05-01T12:00:00Z","locationName":"Utah","latitude":1,"longitude":1,"isPending":false,"status":"verified"}]}"#
        try Data(json.utf8).write(to: url)

        try BackupManager.shared.restore(from: url, persister: store.persister)

        #expect(store.allEntries().first?.entrySource == .backup)
    }

    @Test func autoBackupKeepsRecentCopiesAndTheLargest() async throws {
        let directory = makeDirectory()
        let big = try TestStore()
        for day in 1...5 {
            big.persister.insertEntryIfUnique(date: .local(2024, 1, day), locationName: "Utah", latitude: 1, longitude: 1)
        }
        let small = try TestStore()
        small.persister.insertEntryIfUnique(date: .local(2024, 1, 1), locationName: "Utah", latitude: 1, longitude: 1)

        await BackupManager.shared.performAutoBackup(records: big.allEntries(), directory: directory, now: .local(2024, 1, 1))
        for day in 2...(BackupManager.retainedBackupCount + 3) {
            await BackupManager.shared.performAutoBackup(records: small.allEntries(), directory: directory, now: .local(2024, 2, day))
        }

        let backups = BackupManager.shared.autoBackups(in: directory)
        #expect(backups.count == BackupManager.retainedBackupCount + 1)
        #expect(backups.contains { $0.entryCount == 5 })
    }

    @Test func autoBackupSkipsAnEmptyStore() async {
        let directory = makeDirectory()
        let url = await BackupManager.shared.performAutoBackup(records: [], directory: directory)
        #expect(url == nil)
        #expect(BackupManager.shared.autoBackups(in: directory).isEmpty)
    }
}

@MainActor
struct AlertsAndReportTests {
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    private func addDays(_ name: String, count: Int) {
        for offset in 0..<count {
            let date = Calendar.current.date(byAdding: .day, value: offset, to: .local(2024, 1, 1))!
            store.context.insert(ResidencyLog(date: date, locationName: name, latitude: 1, longitude: 1))
        }
    }

    @Test func alertsFireOncePerMilestone() throws {
        let defaults = try #require(UserDefaults(suiteName: "alerts-\(UUID())"))
        let alerts = ThresholdAlertManager(defaults: defaults)
        addDays("Utah", count: 175)   // 8 to go: the 14-day milestone

        let first = alerts.pendingAlerts(records: store.allEntries(), today: .local(2024, 7, 1))
        let second = alerts.pendingAlerts(records: store.allEntries(), today: .local(2024, 7, 1))

        #expect(first.count == 1)
        #expect(first.first?.id.hasSuffix("|14") == true)
        #expect(second.isEmpty)
    }

    @Test func pdfIncludesSummaryCalendarAndDetailPages() throws {
        addDays("Utah", count: 40)   // two detail pages of 30

        let url = try #require(ExportManager().generatePDF(allRecords: store.allEntries(), forYear: 2024, name: "Test", location: "Utah", today: .local(2024, 3, 1)))
        let document = try #require(PDFDocument(url: url))

        #expect(document.pageCount == 4)
        #expect(document.page(at: 0)?.string?.contains("Record Coverage") == true)
        #expect(document.page(at: 1)?.string?.contains("2024 Calendar") == true)
    }

    @Test func pdfIsNilWithoutCountedEntries() {
        #expect(ExportManager().generatePDF(allRecords: store.allEntries(), forYear: 2024, name: "", location: "") == nil)
    }

    @Test func snapshotSummarizesTheCurrentYear() {
        addDays("Utah", count: 10)

        let snapshot = SnapshotPublisher.makeSnapshot(records: store.allEntries(), today: .local(2024, 1, 20))

        #expect(snapshot.year == 2024)
        #expect(snapshot.location(named: "utah")?.days == 10)
        #expect(snapshot.missingDays == 9)
    }
}

@MainActor
struct TrackingHealthTests {
    @Test func reportsPermissionProblems() throws {
        let provider = MockLocationProvider()
        provider.authorization = LocationAuthorization(status: .authorizedWhenInUse, isReducedAccuracy: true)
        let manager = TrackerManager(locationProvider: provider, geocoderService: MockGeocoderService(), dataPersister: try TestStore().persister, isRecordingEnabled: true)
        manager.isBackgroundRefreshAvailable = false

        #expect(manager.healthIssues == [.whenInUseOnly, .reducedAccuracy, .backgroundRefreshOff])
    }

    @Test func viewingDeviceHasNoIssuesAndSkipsMaintenance() async throws {
        let store = try TestStore()
        store.persister.insertEntryIfUnique(date: .local(2024, 1, 1, 9), locationName: "Utah", latitude: 1, longitude: 1)
        store.context.insert(ResidencyLog(date: .local(2024, 1, 1, 10), locationName: "Utah", latitude: 1, longitude: 1))
        let provider = MockLocationProvider()
        provider.authorization = LocationAuthorization(status: .denied, isReducedAccuracy: false)
        let manager = TrackerManager(locationProvider: provider, geocoderService: MockGeocoderService(), dataPersister: store.persister, isRecordingEnabled: false)

        await manager.runStartupMaintenance()

        #expect(manager.healthIssues.isEmpty)
        #expect(store.allEntries().count == 2, "Only the recording device purges duplicates")
    }

    @Test func visitSourceIsRecorded() async throws {
        let store = try TestStore()
        let manager = TrackerManager(locationProvider: MockLocationProvider(), geocoderService: MockGeocoderService(), dataPersister: store.persister, isRecordingEnabled: true)

        await manager.handleLocation(makeLocation(at: .local(2024, 3, 10)), source: .visit)

        #expect(store.allEntries().first?.entrySource == .visit)
        #expect(store.allEntries().first?.timeZoneIdentifier == TimeZone.current.identifier)
    }
}
