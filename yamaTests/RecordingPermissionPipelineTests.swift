import Testing
@testable import yama

@MainActor
struct RecordingPermissionPipelineTests {
    @Test func prepareToRecordRequestsNotificationPermissionFirst() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()

        let outcome = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: false,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .requestNotificationPermission)
        #expect(pipeline.pendingAction == .start)
        #expect(session.currentSnapshot().hasDraft == false)
    }

    @Test func prepareToRecordRequestsLocationPermissionAfterNotifications() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()

        let outcome = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .denied,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .requestLocationPermission)
        #expect(pipeline.pendingAction == .resume)
        #expect(session.currentSnapshot().hasDraft == false)
    }

    @Test func prepareToRecordRequestsAlwaysPermissionWhenMapPermissionIsWhenInUse() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()

        let outcome = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: true,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .requestAlwaysLocationPermission)
        #expect(pipeline.pendingAction == .start)
    }

    @Test func prepareToRecordEnsuresDraftThenContinuesPendingAction() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()
        let metadata = RecordingRegionMetadata(
            regionID: "region-1",
            regionName: "Region One",
            regionSlug: "region_one",
            source: "online"
        )

        let outcome = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: true,
            locationPermission: .authorizedAlways,
            session: session,
            resolveCurrentRecordingRegionMetadata: { metadata }
        )

        #expect(outcome == .continuePendingAction(.start))
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().regionMetadata == metadata)
    }

    @Test func notificationPermissionDenialPausesDraftWithNotificationInterruption() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        _ = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: false,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let outcome = pipeline.resolveNotificationPermissionResult(
            granted: false,
            locationPermission: .authorizedWhenInUse,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .idle)
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .notificationPermissionRequired)
    }

    @Test func notificationGrantContinuesToLocationPermissionWhenNeeded() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()
        _ = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: false,
            locationPermission: .denied,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let outcome = pipeline.resolveNotificationPermissionResult(
            granted: true,
            locationPermission: .denied,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .requestLocationPermission)
        #expect(pipeline.pendingAction == .resume)
    }

    @Test func locationPermissionDenialPausesDraftWithPermissionLostInterruption() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        _ = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .denied,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let outcome = pipeline.resolveLocationPermissionResult(
            locationPermission: .denied,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .idle)
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .permissionLost)
    }

    @Test func alwaysPermissionDenialPausesAndClearsPendingAction() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        _ = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: true,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let outcome = pipeline.resolveLocationPermissionResult(
            locationPermission: .authorizedWhenInUse,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .idle)
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().interruptionMessage == "Always location permission is required for background recording")
    }

    @Test func locationPermissionGrantReResolvesMetadataAndContinuesPendingAction() {
        let pipeline = RecordingPermissionPipeline()
        let session = RecordingSessionStore()
        _ = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .denied,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let metadata = RecordingRegionMetadata(
            regionID: "region-2",
            regionName: "Region Two",
            regionSlug: "region_two",
            source: "offline"
        )
        let outcome = pipeline.resolveLocationPermissionResult(
            locationPermission: .authorizedAlways,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { metadata }
        )

        #expect(outcome == .continuePendingAction(.resume))
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().regionMetadata == metadata)
    }
}
