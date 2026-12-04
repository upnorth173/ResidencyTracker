import Foundation
import SwiftData
import Testing
@testable import ResidencyTracker

/// Opens stores written by earlier versions of the app and checks nothing is lost.
@MainActor
struct SchemaMigrationTests {
    private func makeStoreURL() -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Migration-\(UUID())", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent("Residency.store")
    }

    @Test func migratesFirstReleaseStore() throws {
        let url = makeStoreURL()
        do {
            let schema = Schema(versionedSchema: SchemaV1.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let old = SchemaV1.ResidencyTracker()
            old.id = "legacy-1"
            old.date = .local(2024, 2, 3)
            old.locationName = "Nevada"
            old.latitude = 39
            old.longitude = -117
            old.status = Constants.verified
            container.mainContext.insert(old)
            try container.mainContext.save()
        }

        let container = try ModelStore.makeContainer(url: url, cloudKit: false)
        let entries = try container.mainContext.fetch(FetchDescriptor<ResidencyTracker>())

        let entry = try #require(entries.first)
        #expect(entries.count == 1)
        #expect(entry.id == "legacy-1")
        #expect(entry.locationName == "Nevada")
        #expect(entry.dayKey == nil)
        #expect(entry.effectiveDayKey == "2024-02-03")
        #expect(entry.locationCode == nil)
    }

    @Test func migratesDayKeyStoreAndBackfillsCodes() throws {
        let url = makeStoreURL()
        do {
            let schema = Schema(versionedSchema: SchemaV2.self)
            let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)])
            let old = SchemaV2.ResidencyTracker()
            old.id = "v2"
            old.date = .local(2024, 2, 3)
            old.dayKey = "2024-02-03"
            old.locationName = "California"
            old.status = Constants.verified
            container.mainContext.insert(old)
            try container.mainContext.save()
        }

        let container = try ModelStore.makeContainer(url: url, cloudKit: false)
        let persister = SwiftDataPersister(modelContext: container.mainContext)
        persister.migrateLocationCodes()

        let entry = try #require(persister.fetchAllEntries().first)
        #expect(entry.dayKey == "2024-02-03")
        #expect(entry.locationCode == "US-CA")
    }

    @Test func evidenceIsStoredInCurrentSchema() throws {
        let store = try TestStore()
        store.context.insert(Evidence(dayKey: "2024-02-03", title: "Hotel receipt", data: Data([1, 2, 3])))
        try store.context.save()

        let evidence = try store.context.fetch(FetchDescriptor<Evidence>())
        #expect(evidence.first?.data == Data([1, 2, 3]))
    }
}

@MainActor
struct LocationKeyTests {
    let store: TestStore

    init() throws {
        store = try TestStore()
    }

    @Test func keysAreLanguageIndependent() {
        #expect(LocationKey.code(forName: "California") == "US-CA")
        #expect(LocationKey.code(forName: "ca") == "US-CA")
        #expect(LocationKey.code(forName: "Germany") == "DE")
        #expect(LocationKey.key(forName: "Somewhere Else") == "somewhere else")
        #expect(LocationKey.displayName(forKey: "US-NY", fallback: "") == "New York")
    }

    @Test func namesInDifferentLanguagesCountTogether() throws {
        let german = ResidencyLog(date: .local(2024, 5, 1), locationName: "Deutschland", latitude: 1, longitude: 1)
        german.locationCode = "DE"   // recorded while the phone was set to German
        store.context.insert(german)
        store.context.insert(ResidencyLog(date: .local(2024, 5, 2), locationName: "Germany", latitude: 1, longitude: 1))

        let stats = ResidencyStats.compute(store.allEntries())

        #expect(stats.count == 1)
        #expect(stats.first?.days == 2)
        #expect(stats.first?.name == Locale.current.localizedString(forRegionCode: "DE"))
    }

    @Test func abbreviationAndFullNameAreTheSameLocation() {
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1, 9), locationName: "California", latitude: 1, longitude: 1)

        let added = store.persister.insertEntryIfUnique(date: .local(2024, 5, 1, 18), locationName: "CA", latitude: 1, longitude: 1)

        #expect(!added)
    }
}
