import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingPermissionPipelineTests {
    @Test func backgroundLocationPermissionUsesAlwaysRequiredMessage() {
        #expect(resolveRecordingLocationPermissionInterruptionMessage(for: .authorizedWhenInUse) == "Background recording requires Always location permission")
        #expect(resolveRecordingLocationPermissionInterruptionMessage(for: .denied) == "Location permission required to continue recording")
    }

    @Test func prepareToRecordRequestsNotificationPermissionFirst() {
        let pipeline = makePipeline()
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
        let pipeline = makePipeline()
        let session = RecordingSessionStore()

        let outcome = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .notDetermined,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .requestLocationPermission)
        #expect(pipeline.pendingAction == .resume)
    }

    @Test func prepareToRecordOpensSettingsWhenLocationPermissionIsDenied() {
        let pipeline = makePipeline()
        let session = RecordingSessionStore()

        let outcome = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .denied,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .openSettings)
        #expect(pipeline.pendingAction == .resume)
    }

    @Test func prepareToRecordRequestsAlwaysPermissionWhenMapPermissionIsWhenInUse() {
        let pipeline = makePipeline()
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

    @Test func refusedAlwaysPermissionPausesAndOpensSettings() {
        let pipeline = makePipeline()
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

        #expect(outcome == .openSettings)
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().interruptionMessage == "Background recording requires Always location permission")
    }

    @Test func refusedAlwaysPermissionOpensSettingsAfterRelaunch() {
        let defaults = makeUserDefaults()
        let session = RecordingSessionStore()
        let firstPipeline = RecordingPermissionPipeline(userDefaults: defaults)
        _ = firstPipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: true,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )
        _ = firstPipeline.resolveLocationPermissionResult(
            locationPermission: .authorizedWhenInUse,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let relaunchedPipeline = RecordingPermissionPipeline(userDefaults: defaults)
        let outcome = relaunchedPipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .openSettings)
    }

    @Test func authorizedAlwaysClearsRefusalAndContinuesRecording() {
        let defaults = makeUserDefaults()
        let session = RecordingSessionStore()
        let pipeline = RecordingPermissionPipeline(userDefaults: defaults)
        _ = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: true,
            locationPermission: .authorizedWhenInUse,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )
        _ = pipeline.resolveLocationPermissionResult(
            locationPermission: .authorizedWhenInUse,
            session: session,
            nowElapsedRealtimeMilliseconds: 1_000,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        let outcome = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .authorizedAlways,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .continuePendingAction(.resume))
        let nextPipeline = RecordingPermissionPipeline(userDefaults: defaults)
        #expect(
            nextPipeline.prepareToRecord(
                action: .start,
                notificationPermissionGranted: true,
                locationPermission: .authorizedWhenInUse,
                session: session,
                resolveCurrentRecordingRegionMetadata: { nil }
            ) == .requestAlwaysLocationPermission
        )
    }

    @Test func notificationPermissionDenialContinuesWhenLocationIsAuthorized() {
        let pipeline = makePipeline()
        let session = RecordingSessionStore()
        let outcome = pipeline.prepareToRecord(
            action: .start,
            notificationPermissionGranted: false,
            locationPermission: .authorizedAlways,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(outcome == .requestNotificationPermission)

        let continuation = pipeline.resolveNotificationPermissionResult(
            locationPermission: .authorizedAlways,
            session: session,
            resolveCurrentRecordingRegionMetadata: { nil }
        )

        #expect(continuation == .continuePendingAction(.start))
        #expect(pipeline.pendingAction == nil)
        #expect(session.currentSnapshot().interruptionReason == nil)
    }

    @Test func locationPermissionDenialPausesDraftWithPermissionLostInterruption() {
        let pipeline = makePipeline()
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        _ = pipeline.prepareToRecord(
            action: .resume,
            notificationPermissionGranted: true,
            locationPermission: .notDetermined,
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
        #expect(session.currentSnapshot().interruptionReason == .permissionLost)
    }
}

@MainActor
private func makePipeline() -> RecordingPermissionPipeline {
    RecordingPermissionPipeline(userDefaults: makeUserDefaults())
}

@MainActor
private func makeUserDefaults() -> UserDefaults {
    let suiteName = "RecordingPermissionPipelineTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suiteName)!
    defaults.removePersistentDomain(forName: suiteName)
    return defaults
}
