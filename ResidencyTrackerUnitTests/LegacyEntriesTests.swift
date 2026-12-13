import Foundation
import SwiftData
import Testing
@testable import ResidencyTracker

/// Entries saved without a day key used to move a day when the phone changed time zone, which let the
/// duplicate check delete the only entry for a day. These reproduce a Florida → Minnesota trip.
@MainActor
struct LegacyEntriesTests {
    let store: TestStore

    /// 4 Nov, 9:39 AM in Florida.
    let morning = utc("2026-11-04T14:39:45Z")
    /// Midnight starting 5 Nov in Florida, but 11 PM on 4 Nov in Minnesota.
    let midnight = utc("2026-11-05T05:00:00Z")

    init() throws {
        store = try TestStore()
    }

    private static func utc(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string)!
    }

    @discardableResult
    private func addLegacy(_ name: String, _ date: Date, id: String? = nil) -> ResidencyLog {
        let entry = ResidencyLog(date: date, locationName: name, latitude: 26.2, longitude: -80.3)
        entry.dayKey = nil
        entry.timeZoneIdentifier = nil
        if let id { entry.id = id }
        store.context.insert(entry)
        return entry
    }

    @Test func backfillUsesTheStatesTimeZoneNotTheDevices() {
        addLegacy("Florida", morning)
        addLegacy("Florida", midnight)

        store.persister.backfillDayKeys()

        let entries = store.allEntries()
        #expect(Set(entries.compactMap(\.dayKey)) == ["2026-11-04", "2026-11-05"])
        #expect(entries.allSatisfy { $0.timeZoneIdentifier == "America/New_York" })
    }

    @Test func purgeNeverDeletesEntriesWithoutAStoredDay() {
        addLegacy("Florida", morning)
        addLegacy("Florida", midnight)

        store.persister.purgeAllDuplicates()
        #expect(store.allEntries().count == 2)

        store.persister.backfillDayKeys()
        store.persister.purgeAllDuplicates()
        #expect(store.allEntries().count == 2)
    }

    @Test func timeZoneFallsBackToTheNearestStateThenLongitude() {
        // A placeholder entry recorded in Florida.
        #expect(LegacyDay.timeZone(locationName: "Pending", latitude: 26.2, longitude: -80.3).identifier == "America/New_York")
        // Paris: far from any state, so solar time (UTC+0 at 2.35° E).
        #expect(LegacyDay.timeZone(locationName: "France", latitude: 48.86, longitude: 2.35).secondsFromGMT() == 0)
    }

    @Test func recoveryRestoresMissingEntriesOnce() throws {
        // The previous store, in the schema it was written with.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Legacy-\(UUID()).store")
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            for (id, name, date) in [("lost", "Florida", morning), ("kept", "Florida", midnight), ("placeholder", "Pending", morning)] {
                let old = SchemaV2.ResidencyTracker()
                old.id = id
                old.date = date
                old.locationName = name
                old.latitude = 26.2
                old.longitude = -80.3
                old.status = Constants.verified
                container.mainContext.insert(old)
            }
            try container.mainContext.save()
        }

        // The current store lost the 4 November entry but still has the midnight one.
        addLegacy("Florida", midnight, id: "kept")
        store.persister.backfillDayKeys()
        let defaults = try #require(UserDefaults(suiteName: "recovery-\(UUID())"))

        let added = LegacyStoreRecovery.recover(from: url, into: store.persister, defaults: defaults)
        let again = LegacyStoreRecovery.recover(from: url, into: store.persister, defaults: defaults)

        #expect(added == 1)
        #expect(again == 0)
        let restored = try #require(store.allEntries().first { $0.dayKey == "2026-11-04" })
        #expect(restored.locationName == "Florida")
        #expect(restored.entrySource == .backup)
        #expect(restored.timeZoneIdentifier == "America/New_York")
        #expect(store.allEntries().count == 2)
    }

    @Test func recoveryWithNoPreviousStoreIsANoOp() throws {
        let defaults = try #require(UserDefaults(suiteName: "recovery-\(UUID())"))
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID()).store")

        #expect(LegacyStoreRecovery.recover(from: missing, into: store.persister, defaults: defaults) == 0)
        #expect(defaults.bool(forKey: LegacyStoreRecovery.completedKey))
    }
}
