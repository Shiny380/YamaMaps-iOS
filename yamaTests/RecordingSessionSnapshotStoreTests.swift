import Testing
@testable import yama

struct RecordingSessionSnapshotStoreTests {
    @Test func loadSnapshotReturnsNilWhenUnset() throws {
        let storage = InMemoryRecordingSessionSnapshotStorage()
        let store = RecordingSessionSnapshotStore(storage: storage)

        #expect(try store.loadSnapshot() == nil)
    }

    @Test func saveAndLoadRoundTripPausedDraft() throws {
        let storage = InMemoryRecordingSessionSnapshotStorage()
        let store = RecordingSessionSnapshotStore(storage: storage)
        let snapshot = RecordingSessionSnapshot(
            status: .paused,
            points: [RecordedTrackPoint(latitude: -35.3, longitude: 149.1, timeEpochMilliseconds: 1000)],
            accumulatedRecordedMilliseconds: 2500,
            hasStartedRecording: true,
            regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region", regionSlug: "region", source: "online")
        )

        try store.saveSnapshot(snapshot)
        let loaded = try #require(try store.loadSnapshot())

        #expect(loaded == snapshot)
    }

    @Test func saveSnapshotClearsStorageWhenDraftIsMissing() throws {
        let storage = InMemoryRecordingSessionSnapshotStorage()
        let store = RecordingSessionSnapshotStore(storage: storage)

        try store.saveSnapshot(RecordingSessionSnapshot())

        #expect(storage.values.isEmpty)
        #expect(try store.loadSnapshot() == nil)
    }

    @Test func recoverRecordingSnapshotRebasesActiveTimerForCurrentProcess() {
        let snapshot = RecordingSessionSnapshot(
            status: .recording,
            points: [RecordedTrackPoint(latitude: -35.3, longitude: 149.1, timeEpochMilliseconds: 1000)],
            accumulatedRecordedMilliseconds: 2500,
            activeRecordingStartedElapsedRealtimeMilliseconds: 42,
            hasStartedRecording: true,
            regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region", regionSlug: "region", source: "online")
        )

        let recovered = recoverRecordingSessionSnapshotForCurrentProcess(
            snapshot,
            nowElapsedRealtimeMilliseconds: 9000
        )

        #expect(recovered.status == .recording)
        #expect(recovered.accumulatedRecordedMilliseconds == 2500)
        #expect(recovered.activeRecordingStartedElapsedRealtimeMilliseconds == 9000)
        #expect(recovered.points == snapshot.points)
    }

    @Test func recoverPausedSnapshotLeavesTimerUntouched() {
        let snapshot = RecordingSessionSnapshot(
            status: .paused,
            points: [RecordedTrackPoint(latitude: -35.3, longitude: 149.1, timeEpochMilliseconds: 1000)],
            accumulatedRecordedMilliseconds: 2500,
            hasStartedRecording: true
        )

        let recovered = recoverRecordingSessionSnapshotForCurrentProcess(
            snapshot,
            nowElapsedRealtimeMilliseconds: 9000
        )

        #expect(recovered == snapshot)
    }
}

private final class InMemoryRecordingSessionSnapshotStorage: RecordingSessionSnapshotKeyValueStoring {
    var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }
}
