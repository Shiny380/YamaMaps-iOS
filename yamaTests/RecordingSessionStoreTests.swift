import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingSessionStoreTests {
    @Test func runtimeExposesOneGlobalSessionStoreSingleton() {
        #expect(RecordingRuntime.session === RecordingRuntime.session)
        #expect(RecordingSessionStore.shared === RecordingRuntime.session)
    }

    @Test func freshStoresDoNotRestoreAnotherStoreDraft() {
        let first = RecordingSessionStore()
        first.ensureDraft(regionMetadata: nil)
        first.start(nowElapsedRealtimeMilliseconds: 100)
        first.appendPoint(RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 100))

        let restartedStore = RecordingSessionStore()

        #expect(restartedStore.currentSnapshot() == RecordingSessionSnapshot())
    }

    @Test func legacySnapshotIsCleared() {
        let suiteName = "RecordingSessionStoreTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("legacy", forKey: "recording_session_snapshot_json")

        clearLegacyRecordingSessionSnapshot(using: defaults)

        #expect(defaults.string(forKey: "recording_session_snapshot_json") == nil)
    }

    @Test func idleSessionDoesNotTreatRegionMetadataAsDraft() {
        let store = RecordingSessionStore()
        let regionMetadata = RecordingRegionMetadata(
            regionID: "region-1",
            regionName: "Alps",
            regionSlug: "alps",
            source: "online"
        )

        store.updateRegionMetadata(regionMetadata)

        let snapshot = store.currentSnapshot()
        #expect(snapshot.hasDraft == false)
        #expect(snapshot.regionMetadata == nil)
    }

    @Test func ensureDraftCreatesPausedDraftAndRegionMetadataOnlyUpdatesExistingDraft() {
        let store = RecordingSessionStore()
        let initialMetadata = RecordingRegionMetadata(
            regionID: "region-1",
            regionName: "Alps",
            regionSlug: "alps",
            source: "online"
        )
        let updatedMetadata = RecordingRegionMetadata(
            regionID: "region-2",
            regionName: "Valley",
            regionSlug: "valley",
            source: "online"
        )

        store.ensureDraft(regionMetadata: initialMetadata)

        let draftSnapshot = store.currentSnapshot()
        #expect(draftSnapshot.hasDraft)
        #expect(draftSnapshot.status == .paused)
        #expect(draftSnapshot.regionMetadata?.regionSlug == "alps")

        store.updateRegionMetadata(updatedMetadata)

        let updatedSnapshot = store.currentSnapshot()
        #expect(updatedSnapshot.regionMetadata?.regionID == "region-2")
        #expect(updatedSnapshot.regionMetadata?.regionSlug == "valley")
    }

    @Test func recordedDurationCountsOnlyWhileActivelyRecording() {
        let store = RecordingSessionStore()

        store.ensureDraft(regionMetadata: RecordingRegionMetadata(
            regionID: "region-1",
            regionName: "Alps",
            regionSlug: "alps",
            source: "online"
        ))
        store.resume(nowElapsedRealtimeMilliseconds: 1_000)
        store.pause(nowElapsedRealtimeMilliseconds: 4_000)
        store.resume(nowElapsedRealtimeMilliseconds: 9_000)

        #expect(store.recordedDurationMilliseconds(nowElapsedRealtimeMilliseconds: 11_000) == 5_000)
    }

    @Test func appendPointAccumulatesTotalsMatchingFullRouteStats() {
        let store = RecordingSessionStore()
        store.ensureDraft(regionMetadata: nil)
        store.start(nowElapsedRealtimeMilliseconds: 1_000)
        [
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1, elevationMeters: 100),
            RecordedTrackPoint(latitude: -36.0001, longitude: 148.0001, timeEpochMilliseconds: 2, elevationMeters: 112),
            RecordedTrackPoint(latitude: -36.0002, longitude: 148.0002, timeEpochMilliseconds: 3, elevationMeters: 107.5),
            RecordedTrackPoint(latitude: -36.0003, longitude: 148.0003, timeEpochMilliseconds: 4, elevationMeters: 121)
        ].forEach(store.appendPoint)

        let snapshot = store.currentSnapshot()
        let fullStats = calculateRecordedRouteStats(
            points: snapshot.points,
            recordedDurationMilliseconds: 900_000
        )

        #expect(abs(snapshot.routeTotals.totalDistanceMeters - fullStats.totalDistanceMeters) < 0.0001)
        #expect(abs(snapshot.routeTotals.totalAscentMeters - fullStats.totalAscentMeters) < 0.0001)
        #expect(abs(snapshot.routeTotals.totalDescentMeters - fullStats.totalDescentMeters) < 0.0001)
    }

    @Test func appendPointKeepsTotalsZeroForFirstPointAndMissingElevation() {
        let store = RecordingSessionStore()
        store.ensureDraft(regionMetadata: nil)
        store.start(nowElapsedRealtimeMilliseconds: 1_000)
        store.appendPoint(RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1))

        #expect(store.currentSnapshot().routeTotals == RecordingRouteTotals())

        store.appendPoint(
            RecordedTrackPoint(latitude: -36.0001, longitude: 148.0001, timeEpochMilliseconds: 2, elevationMeters: 112)
        )
        let totals = store.currentSnapshot().routeTotals
        #expect(totals.totalDistanceMeters > 0)
        #expect(totals.totalAscentMeters == 0)
        #expect(totals.totalDescentMeters == 0)
    }

    @Test func clearDraftResetsRouteTotals() {
        let store = RecordingSessionStore()
        store.ensureDraft(regionMetadata: nil)
        store.start(nowElapsedRealtimeMilliseconds: 1_000)
        store.appendPoint(RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1))
        store.appendPoint(RecordedTrackPoint(latitude: -36.0001, longitude: 148.0001, timeEpochMilliseconds: 2))

        store.clearDraft()

        #expect(store.currentSnapshot().routeTotals == RecordingRouteTotals())
    }

    @Test func saveVisibilityIsOnlyTrueWhenPausedAndPointsExist() {
        let store = RecordingSessionStore()

        store.ensureDraft(regionMetadata: nil)
        #expect(canSaveRecordedRoute(store.currentSnapshot()) == false)

        store.resume(nowElapsedRealtimeMilliseconds: 1_000)
        store.appendPoint(RecordedTrackPoint(
            latitude: -36,
            longitude: 148,
            timeEpochMilliseconds: 1_500
        ))
        #expect(canSaveRecordedRoute(store.currentSnapshot()) == false)

        store.pause(nowElapsedRealtimeMilliseconds: 2_000)
        #expect(canSaveRecordedRoute(store.currentSnapshot()))
    }

    @Test func cancelConfirmationDependsOnRecordedPoints() {
        let emptySnapshot = RecordingSessionSnapshot(status: .paused, points: [])
        let populatedSnapshot = RecordingSessionSnapshot(
            status: .paused,
            points: [RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1_000)]
        )

        #expect(shouldConfirmCancelRecording(emptySnapshot) == false)
        #expect(shouldConfirmCancelRecording(populatedSnapshot))
    }

    @Test func pausingForInterruptionKeepsDraftButClearsActiveTimer() {
        let store = RecordingSessionStore()
        store.ensureDraft(regionMetadata: nil)
        store.start(nowElapsedRealtimeMilliseconds: 5_000)
        store.appendPoint(RecordedTrackPoint(
            latitude: -36,
            longitude: 148,
            timeEpochMilliseconds: 6_000
        ))

        store.pause(
            nowElapsedRealtimeMilliseconds: 7_500,
            interruptionReason: .locationUnavailable,
            interruptionMessage: "Location unavailable"
        )

        let snapshot = store.currentSnapshot()
        #expect(snapshot.status == .paused)
        #expect(snapshot.points.count == 1)
        #expect(snapshot.interruptionReason == .locationUnavailable)
        #expect(snapshot.interruptionMessage == "Location unavailable")
        #expect(snapshot.activeRecordingStartedElapsedRealtimeMilliseconds == nil)
    }

    @Test func snapshotRouteUsesCurrentDraftState() {
        let store = RecordingSessionStore()
        store.ensureDraft(regionMetadata: RecordingRegionMetadata(
            regionID: "region-7",
            regionName: "Valley",
            regionSlug: "valley",
            source: "offline"
        ))
        store.start(nowElapsedRealtimeMilliseconds: 10)
        store.appendPoint(RecordedTrackPoint(
            latitude: -35.9,
            longitude: 148.2,
            timeEpochMilliseconds: 50
        ))
        store.pause(nowElapsedRealtimeMilliseconds: 100)

        let route = store.snapshotRoute(
            name: " valley_walk ",
            exportedAtEpochMilliseconds: 200,
            nowElapsedRealtimeMilliseconds: 100
        )

        #expect(route.name == "valley_walk")
        #expect(route.points.count == 1)
        #expect(route.recordedDurationMilliseconds == 90)
        #expect(route.regionMetadata?.regionSlug == "valley")
    }

    @Test func clearDraftReturnsIdleState() {
        let store = RecordingSessionStore()
        store.ensureDraft(regionMetadata: RecordingRegionMetadata(
            regionID: "region-7",
            regionName: "Valley",
            regionSlug: "valley",
            source: "offline"
        ))
        store.start(nowElapsedRealtimeMilliseconds: 10)
        store.appendPoint(RecordedTrackPoint(
            latitude: -35.9,
            longitude: 148.2,
            timeEpochMilliseconds: 50
        ))
        store.pause(nowElapsedRealtimeMilliseconds: 100)

        store.clearDraft()

        let snapshot = store.currentSnapshot()
        #expect(snapshot.status == .idle)
        #expect(snapshot.points.isEmpty)
        #expect(snapshot.regionMetadata == nil)
    }
}
