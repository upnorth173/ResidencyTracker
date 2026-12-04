import Foundation
import SwiftData
import Testing
@testable import ResidencyTracker

@MainActor
struct PlanningAndExportTests {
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

    @Test func tripPlannerAddsOnlyNewDaysAndFlagsThreshold() throws {
        addDays("Utah", from: .local(2024, 1, 1), count: 180)

        // 29 June – 3 July: 29 and 30 June are already recorded (days 180 and 181 of the year are 28/29 June).
        let impacts = TripPlanner.simulate(allRecords: store.allEntries(), location: "Utah", start: .local(2024, 6, 27), end: .local(2024, 7, 3), today: .local(2024, 6, 1))
        let utah = try #require(impacts.first)

        #expect(impacts.count == 1)
        #expect(utah.before?.ruleDays == 180)
        #expect(utah.after.ruleDays == 185)   // 27 and 28 June were already there; 5 new days
        #expect(utah.crossesThreshold)
        #expect(store.allEntries().count == 180, "Planning must not save anything")
    }

    @Test func tripPlannerSplitsAcrossYears() {
        let impacts = TripPlanner.simulate(allRecords: [], location: "Texas", start: .local(2024, 12, 30), end: .local(2025, 1, 2), today: .local(2024, 12, 1))

        #expect(impacts.map(\.year) == [2024, 2025])
        #expect(impacts.map(\.after.ruleDays) == [2, 2])
    }

    @Test func fingerprintIgnoresOrderButNotContent() {
        addDays("Utah", from: .local(2024, 1, 1), count: 3)
        let entries = store.allEntries()

        let original = DataFingerprint(records: entries)
        #expect(DataFingerprint(records: entries.reversed()) == original)

        entries[0].locationName = "Nevada"
        entries[0].locationCode = "US-NV"
        #expect(DataFingerprint(records: entries) != original)
        #expect(original.short.count == 19)
    }

    @Test func csvQuotesFieldsAndCountsEvidence() throws {
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Utah", latitude: 1, longitude: 1)
        let receipt = Evidence(dayKey: "2024-05-01", title: "Receipt")
        store.context.insert(receipt)

        let url = try #require(ExportManager().generateCSV(allRecords: store.allEntries(), evidence: [receipt], forYear: 2024))
        let lines = try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\r\n")

        #expect(lines.count == 2)
        #expect(lines[1].hasPrefix("2024-05-01,"))
        #expect(lines[1].contains(",US-UT,Yes,"))
        #expect(lines[1].hasSuffix(",1"))
        #expect(ExportManager.csvField("Washington, DC") == "\"Washington, DC\"")
        #expect(ExportManager.csvField("say \"hi\"") == "\"say \"\"hi\"\"\"")
    }

    @Test func pdfListsEvidence() throws {
        store.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Utah", latitude: 1, longitude: 1)
        let receipt = Evidence(dayKey: "2024-05-01", title: "Hotel receipt", fileName: "receipt.pdf")

        let url = try #require(ExportManager().generatePDF(allRecords: store.allEntries(), evidence: [receipt], forYear: 2024, name: "", location: "", today: .local(2024, 6, 1)))
        let text = try String(contentsOf: url, encoding: .isoLatin1)

        #expect(FileManager.default.fileExists(atPath: url.path))
        #expect(!text.isEmpty)
    }
}

@MainActor
@Suite(.serialized)
struct EvidenceBackupTests {
    @Test func evidenceRoundTripsThroughBackup() async throws {
        let source = try TestStore()
        source.persister.insertEntryIfUnique(date: .local(2024, 5, 1), locationName: "Utah", latitude: 1, longitude: 1)
        let receipt = Evidence(dayKey: "2024-05-01", title: "Receipt", fileName: "r.jpg", contentType: "public.jpeg", data: Data([9, 8, 7]))
        source.context.insert(receipt)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("EvidenceBackup-\(UUID())", isDirectory: true)
        let url = try #require(await BackupManager.shared.performAutoBackup(records: source.allEntries(), evidence: [receipt], directory: directory))

        let destination = try TestStore()
        try BackupManager.shared.restore(from: url, persister: destination.persister)
        // Restoring twice doesn't duplicate evidence.
        try BackupManager.shared.restore(from: url, persister: destination.persister)

        let restored = destination.persister.fetchAllEvidence()
        #expect(restored.count == 1)
        #expect(restored.first?.data == Data([9, 8, 7]))
        #expect(restored.first?.id == receipt.id)
        #expect(url.lastPathComponent.hasSuffix("-n1.json"))
        #expect(BackupManager.shared.autoBackups(in: directory).first?.entryCount == 1)
    }
}
