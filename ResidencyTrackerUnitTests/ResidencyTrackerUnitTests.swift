import Foundation
import SwiftData
import Testing
@testable import ResidencyTracker

@MainActor
struct DataPersisterTests {
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    @Test func insertKeepsExactTimeAndDayKey() throws {
        let exactTime = Date.local(2024, 6, 15, 10, 0)

        let inserted = store.persister.insertEntryIfUnique(date: exactTime, locationName: "California", latitude: 0, longitude: 0)

        #expect(inserted)
        let fetched = store.persister.fetchEntries(for: exactTime)
        #expect(fetched.count == 1)
        #expect(fetched.first?.date == exactTime, "Should keep the exact time, not normalize to midnight")
        #expect(fetched.first?.dayKey == "2024-06-15")
    }

    @Test func insertSkipsSameDayAndLocationIgnoringCase() {
        let morning = Date.local(2024, 6, 15, 8)
        let evening = Date.local(2024, 6, 15, 20)

        #expect(store.persister.insertEntryIfUnique(date: morning, locationName: "California", latitude: 0, longitude: 0))
        #expect(!store.persister.insertEntryIfUnique(date: evening, locationName: " california ", latitude: 0, longitude: 0))
        #expect(store.allEntries().count == 1)
    }

    @Test func insertAllowsDifferentLocationOrDay() {
        #expect(store.persister.insertEntryIfUnique(date: .local(2024, 6, 15), locationName: "California", latitude: 0, longitude: 0))
        #expect(store.persister.insertEntryIfUnique(date: .local(2024, 6, 15), locationName: "Nevada", latitude: 0, longitude: 0))
        #expect(store.persister.insertEntryIfUnique(date: .local(2024, 6, 16), locationName: "California", latitude: 0, longitude: 0))
        #expect(store.allEntries().count == 3)
    }

    @Test func fetchByDayFindsLegacyEntriesWithoutDayKey() {
        let legacy = ResidencyLog(date: .local(2024, 6, 15, 23, 30), locationName: "Texas", latitude: 0, longitude: 0)
        legacy.dayKey = nil
        store.context.insert(legacy)
        store.persister.save()

        #expect(store.persister.fetchEntries(forDayKey: "2024-06-15").count == 1)
        #expect(store.persister.fetchEntries(forDayKey: "2024-06-16").isEmpty)
        #expect(!store.persister.insertEntryIfUnique(date: .local(2024, 6, 15, 9), locationName: "Texas", latitude: 0, longitude: 0))
    }

    @Test func migrateUnknownToPending() {
        store.context.insert(ResidencyLog(date: Date(), locationName: "Unknown", latitude: 0, longitude: 0))
        store.context.insert(ResidencyLog(date: Date(), locationName: "Known", latitude: 0, longitude: 0))
        store.persister.save()

        store.persister.migrateUnknownToPending()

        let all = store.allEntries()
        #expect(all.filter { $0.locationName == Constants.pendingName && $0.isPending == true && $0.status == Constants.pending }.count == 1)
        #expect(all.filter { $0.locationName == "Known" }.count == 1)
    }

    @Test func migrateLocationNamesNormalizesStates() {
        let cityState = ResidencyLog(date: Date(), locationName: "Austin, TX", latitude: 0, longitude: 0)
        let abbreviation = ResidencyLog(date: Date(), locationName: "ca", latitude: 0, longitude: 0)
        let country = ResidencyLog(date: Date(), locationName: "Canada", latitude: 0, longitude: 0)
        [cityState, abbreviation, country].forEach(store.context.insert)
        store.persister.save()

        store.persister.migrateLocationNames()

        #expect(cityState.locationName == "Texas")
        #expect(abbreviation.locationName == "California")
        #expect(country.locationName == "Canada")
    }

    @Test func purgeKeepsEarliestEntryPerDayAndLocation() {
        let early = ResidencyLog(date: .local(2024, 6, 15, 8), locationName: "Ohio", latitude: 0, longitude: 0)
        let late = ResidencyLog(date: .local(2024, 6, 15, 20), locationName: "ohio", latitude: 0, longitude: 0)
        let otherDay = ResidencyLog(date: .local(2024, 6, 16, 8), locationName: "Ohio", latitude: 0, longitude: 0)
        [early, late, otherDay].forEach(store.context.insert)
        store.persister.save()

        store.persister.purgeAllDuplicates()

        let remaining = store.allEntries()
        #expect(remaining.count == 2)
        #expect(remaining.contains { $0.date == early.date })
        #expect(!remaining.contains { $0.date == late.date })
    }

    @Test func integrityCheckFlagsMissingCoordinatesButNotPending() {
        let missing = ResidencyLog(date: Date(), locationName: "Utah", latitude: 0, longitude: 0)
        let pending = ResidencyLog(date: Date(), locationName: Constants.pendingName, latitude: 0, longitude: 0)
        [missing, pending].forEach(store.context.insert)

        store.persister.checkDataIntegrity()

        #expect(missing.status == Constants.error)
        #expect(pending.status != Constants.error)
    }
}
