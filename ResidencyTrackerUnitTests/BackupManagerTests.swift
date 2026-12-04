import Foundation
import SwiftData
import Testing
@testable import ResidencyTracker

/// Serialized because exports share one temporary file.
@MainActor
@Suite(.serialized)
struct BackupManagerTests {
    @Test func exportAndRestoreRoundTripPreservesFields() async throws {
        let source = try TestStore()
        source.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Oregon", latitude: 44, longitude: -120)
        source.persister.insertEntry(date: .local(2024, 5, 2), locationName: Constants.pendingName, latitude: 45, longitude: -121, isPending: true, status: Constants.pending)

        let url = try #require(await BackupManager.shared.exportData(records: source.allEntries()))

        let destination = try TestStore()
        let added = try BackupManager.shared.restore(from: url, persister: destination.persister)

        #expect(added == 2)
        let restored = destination.allEntries()
        let pending = try #require(restored.first { $0.status == Constants.pending })
        #expect(pending.isPending == true)
        #expect(pending.dayKey == "2024-05-02")
        #expect(restored.contains { $0.locationName == "Oregon" && $0.latitude == 44 })
    }

    @Test func restorePreservesAuditFields() async throws {
        let source = try TestStore()
        let log = ResidencyLog(date: .local(2024, 5, 1), locationName: "Oregon", latitude: 1, longitude: 1, source: .visit, timeZoneIdentifier: "America/Los_Angeles")
        log.markEdited(newLocationName: "Idaho")
        log.locationName = "Idaho"
        source.context.insert(log)

        let url = try #require(await BackupManager.shared.exportData(records: source.allEntries()))
        let destination = try TestStore()
        try BackupManager.shared.restore(from: url, persister: destination.persister)

        let restored = try #require(destination.allEntries().first)
        #expect(restored.entrySource == .visit)
        #expect(restored.originalLocationName == "Oregon")
        #expect(restored.modifiedAt != nil)
        #expect(restored.timeZoneIdentifier == "America/Los_Angeles")
    }

    @Test func restoreMergesWithoutDeletingExistingEntries() async throws {
        let store = try TestStore()
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1, 9), locationName: "Idaho", latitude: 1, longitude: 1)
        let url = try #require(await BackupManager.shared.exportData(records: store.allEntries()))

        // A manual entry made after the backup, on the same day.
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1, 18), locationName: "Montana", latitude: 2, longitude: 2)

        let added = try BackupManager.shared.restore(from: url, persister: store.persister)

        #expect(added == 0)
        #expect(Set(store.allEntries().compactMap(\.locationName)) == ["Idaho", "Montana"])
    }

    @Test func restoreRejectsInvalidFile() throws {
        let store = try TestStore()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("not-a-backup-\(UUID()).json")
        try Data("{\"hello\": 1}".utf8).write(to: url)

        #expect(throws: BackupError.self) {
            try BackupManager.shared.restore(from: url, persister: store.persister)
        }
    }
}
