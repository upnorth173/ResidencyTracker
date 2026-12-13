import Foundation
import CoreLocation
import SwiftData
import Testing
@testable import ResidencyTracker

@MainActor
struct TrackerManagerTests {
    let store: TestStore
    let geocoder = MockGeocoderService()
    let provider = MockLocationProvider()

    init() throws {
        store = try TestStore()
    }

    private func makeManager(recording: Bool = true) -> TrackerManager {
        TrackerManager(locationProvider: provider, geocoderService: geocoder, dataPersister: store.persister, isRecordingEnabled: recording)
    }

    @Test func recordsEntryAtLocationTimestamp() async {
        let manager = makeManager()
        let timestamp = Date.local(2024, 3, 10, 15, 30)

        await manager.handleLocation(makeLocation(at: timestamp))

        let entries = store.allEntries()
        #expect(entries.count == 1)
        #expect(entries.first?.date == timestamp, "A delayed fix must be recorded on the day it was taken")
        #expect(entries.first?.locationName == "TestState")
        #expect(manager.lastSyncTime != nil)
    }

    @Test func repeatedFixesOnSameDayCreateOneEntry() async {
        let manager = makeManager()

        for minute in [0, 5, 10] {
            await manager.handleLocation(makeLocation(at: .local(2024, 3, 10, 12, minute)))
        }

        #expect(store.allEntries().count == 1)
    }

    @Test func repeatedFixesAreDroppedBeforeGeocoding() async {
        let manager = makeManager()

        for minute in [0, 5, 10] {
            await manager.handleLocation(makeLocation(at: .local(2024, 3, 10, 12, minute)))
        }
        // Far enough away to be worth resolving.
        await manager.handleLocation(makeLocation(latitude: 38.5, at: .local(2024, 3, 10, 12, 15)))

        #expect(geocoder.callCount == 2)
    }

    @Test func lateResolvingPendingEntryDoesNotReplaceTheDaysFirstEntry() async {
        let manager = makeManager()
        // Recorded just after midnight, then a fix that couldn't be geocoded until the afternoon.
        store.persister.insertEntryIfUnique(date: .local(2024, 3, 10, 0, 1), locationName: "TestState", latitude: 37, longitude: -122)
        store.persister.insertEntry(date: .local(2024, 3, 10, 16, 47), locationName: Constants.pendingName, latitude: 37, longitude: -122, isPending: true, status: Constants.pending)

        await manager.resolvePendingEntries()

        let entries = store.allEntries()
        #expect(entries.count == 1)
        #expect(entries.first?.date == .local(2024, 3, 10, 0, 1))
    }

    @Test func arrivalFixesAreRequestedAtMostEveryTenMinutes() {
        let manager = makeManager()
        let start = Date.local(2024, 3, 10, 9)

        // Stop-and-go: moving and stopping every minute for half an hour.
        for minute in 0..<30 {
            let now = start.addingTimeInterval(Double(minute) * 60)
            manager.didUpdateMotion(false, now: now)
            manager.didUpdateMotion(true, now: now.addingTimeInterval(30))
        }

        #expect(provider.requestCount == 3)
    }

    @Test func newDayIsRecordedDespiteCooldown() async {
        let manager = makeManager()

        await manager.handleLocation(makeLocation(at: .local(2024, 3, 10, 23, 50)))
        await manager.handleLocation(makeLocation(at: .local(2024, 3, 11, 0, 5)))

        let days = Set(store.allEntries().map(\.effectiveDayKey))
        #expect(days == ["2024-03-10", "2024-03-11"])
    }

    @Test func geocodeFailureCreatesOnePendingEntryPerDay() async {
        geocoder.result = nil
        let manager = makeManager()

        for minute in [0, 1, 2] {
            await manager.handleLocation(makeLocation(at: .local(2024, 3, 10, 12, minute)))
        }

        let pending = store.persister.fetchPendingLogs()
        #expect(pending.count == 1)
        #expect(pending.first?.date == .local(2024, 3, 10, 12, 2))
    }

    @Test func pendingEntryFromEarlierDayIsNotMoved() async {
        geocoder.result = nil
        let manager = makeManager()

        await manager.handleLocation(makeLocation(at: .local(2024, 3, 10, 12)))
        await manager.handleLocation(makeLocation(at: .local(2024, 3, 11, 12)))

        let days = Set(store.persister.fetchPendingLogs().map(\.effectiveDayKey))
        #expect(days == ["2024-03-10", "2024-03-11"])
    }

    @Test func resolvingPendingEntryRemovesDuplicate() async {
        let manager = makeManager()
        store.persister.insertEntry(date: .local(2024, 3, 10, 9), locationName: Constants.pendingName, latitude: 37, longitude: -122, isPending: true, status: Constants.pending)
        store.persister.insertEntryIfUnique(date: .local(2024, 3, 10, 18), locationName: "TestState", latitude: 37, longitude: -122)

        await manager.resolvePendingEntries()

        let entries = store.allEntries()
        #expect(entries.count == 1)
        #expect(entries.first?.status == Constants.verified)
        #expect(store.persister.fetchPendingLogs().isEmpty)
    }

    @Test func nonRecordingDeviceIgnoresLocations() async {
        let manager = makeManager(recording: false)

        manager.start()
        await manager.handleLocation(makeLocation(at: .local(2024, 3, 10)))
        manager.performDailyHeartbeat()

        #expect(store.allEntries().isEmpty)
        #expect(provider.startCount == 0)
        #expect(provider.requestCount == 0)
    }

    @Test func heartbeatRequestsLocationOnlyWhenTodayIsMissing() {
        let manager = makeManager()

        manager.performDailyHeartbeat()
        #expect(provider.requestCount == 1)

        store.persister.insertEntryIfUnique(date: Date(), locationName: "TestState", latitude: 0, longitude: 0)
        manager.performDailyHeartbeat()
        #expect(provider.requestCount == 1)
    }
}
