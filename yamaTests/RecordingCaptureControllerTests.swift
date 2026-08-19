import CoreLocation
import Foundation
import Testing
@testable import yama

@MainActor
struct RecordingCaptureControllerTests {
    @Test func startPausesWithPermissionLostWhenPermissionMissing() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: nil)
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 2_000 },
            hasLocationPermission: { false }
        )

        await controller.start()

        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .permissionLost)
        #expect(provider.lastKnownLocationRequestCount == 0)
        #expect(controller.isRunning == false)
    }

    @Test func startWaitsForUpdateWhenNoBaselineLocationExists() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: nil)
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 2_000 },
            hasLocationPermission: { true }
        )

        await controller.start()

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for an accurate location update")
        #expect(provider.lastKnownLocationRequestCount == 0)
        #expect(provider.startRequestCount == 1)
    }

    @Test func startWaitsForUpdateWhenBaselineLocationIsStaleOrInaccurate() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: MapCurrentLocation(
            latitude: -36,
            longitude: 148,
            timestamp: Date(timeIntervalSince1970: 1),
            capturedAtUptimeSeconds: 1,
            horizontalAccuracyMeters: 101,
            sourceDescription: "Core Location"
        ))
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for an accurate location update")
        #expect(provider.lastKnownLocationRequestCount == 0)
        #expect(provider.startRequestCount == 1)
    }

    @Test func startMarksSessionRecordingAndStartsLiveUpdatesImmediately() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: MapCurrentLocation(
            latitude: -36,
            longitude: 148,
            timestamp: Date(timeIntervalSince1970: 10),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        ))
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().hasStartedRecording)
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for an accurate location update")
        #expect(provider.lastKnownLocationRequestCount == 0)
        #expect(provider.startRequestCount == 1)
        #expect(controller.isRunning)
    }

    @Test func syncWithSessionStopsUpdatesWhenSessionIsNotRecording() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: MapCurrentLocation(
            latitude: -36,
            longitude: 148,
            timestamp: Date(timeIntervalSince1970: 10),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        ))
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        controller.pause()
        controller.syncWithSession()

        #expect(provider.stopCount == 1)
        #expect(controller.isRunning == false)
    }

    @Test func availabilityFalseSetsWarningWithoutPausingDraft() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: MapCurrentLocation(
            latitude: -36,
            longitude: 148,
            timestamp: Date(timeIntervalSince1970: 10),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 5,
            sourceDescription: "Core Location"
        ))
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        provider.emitAvailability(false)
        await Task.yield()

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().recordingWarningMessage == "Location temporarily unavailable")

        provider.emitAvailability(true)
        await Task.yield()

        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for an accurate location update")
    }

    @Test func poorAccuracyWarnsWithoutPausingAndAcceptedPointClearsWarning() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let controller = makeController(session: session, provider: provider)

        await controller.start()
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for an accurate location update")

        provider.emitUpdate([location(accuracy: 101, timestamp: 19)])

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().recordingWarningMessage == "GPS accuracy is poor; recording will continue")

        provider.emitUpdate([location(accuracy: 75, timestamp: 20)])

        #expect(session.currentSnapshot().points.count == 1)
        #expect(session.currentSnapshot().recordingWarningMessage == nil)
    }

    @Test func locationCallbackRefreshesLiveDuration() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        var now: Int64 = 1_000
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { now },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        now = 5_000
        provider.emitUpdate([location(accuracy: 75, timestamp: 20)])
        #expect(session.liveRecordedDurationMilliseconds == 4_000)

        now = 8_000
        #expect(session.liveRecordedDurationMilliseconds == 4_000)

        provider.emitUpdate([location(accuracy: 75, timestamp: 21)])
        #expect(session.liveRecordedDurationMilliseconds == 7_000)
    }

    @Test func callbackBatchRecordsEveryAcceptedPoint() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let controller = makeController(session: session, provider: provider)

        await controller.start()
        provider.emitUpdate([
            location(accuracy: 75, timestamp: 19),
            location(accuracy: 75, timestamp: 20)
        ])

        #expect(session.currentSnapshot().points.count == 2)
    }

    @Test func staleFailureDoesNotPauseReplacementSubscription() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        var now: Int64 = 1_000
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { now },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        now = 31_000
        controller.checkLocationHealth()
        provider.emitFailure(TestRecordingError.failed, subscriptionIndex: 0)

        #expect(session.currentSnapshot().status == .recording)
        #expect(provider.startRequestCount == 2)
    }

    @Test func healthCheckRestartsSilentSubscriptionAtThreshold() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        var now: Int64 = 1_000
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { now },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        now = 30_999
        controller.checkLocationHealth()
        #expect(provider.startRequestCount == 1)

        now = 31_000
        controller.checkLocationHealth()
        #expect(provider.startRequestCount == 2)
        #expect(provider.stopCount == 1)
    }

    @Test func unknownLocationFailureKeepsRecordingActive() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let controller = makeController(session: session, provider: provider)

        await controller.start()
        provider.emitFailure(CLError(.locationUnknown))

        #expect(session.currentSnapshot().status == .recording)
        #expect(controller.isRunning)
        #expect(provider.stopCount == 0)
    }

    @Test func deniedLocationFailureStopsRecording() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let controller = makeController(session: session, provider: provider)

        await controller.start()
        provider.emitFailure(CLError(.denied))

        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .permissionLost)
        #expect(provider.stopCount == 1)
    }

    @Test func providerFailureRecoversAfterBackoffWithoutPausingDraft() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        var now: Int64 = 1_000
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { now },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        provider.emitFailure(TestRecordingError.failed)
        controller.checkLocationHealth()
        now = 31_000
        controller.checkLocationHealth()

        #expect(session.currentSnapshot().status == .recording)
        #expect(provider.startRequestCount == 2)
        #expect(controller.isRunning)
    }

    private func makeController(
        session: RecordingSessionStore,
        provider: FakeRecordingLocationProvider
    ) -> RecordingCaptureController {
        RecordingCaptureController(
            session: session,
            locationProvider: provider,
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )
    }

    private func baselineLocation() -> MapCurrentLocation {
        location(accuracy: 5, timestamp: 10)
    }

    private func location(accuracy: Double, timestamp: TimeInterval) -> MapCurrentLocation {
        MapCurrentLocation(
            latitude: -36,
            longitude: 148,
            timestamp: Date(timeIntervalSince1970: timestamp),
            capturedAtUptimeSeconds: timestamp,
            horizontalAccuracyMeters: accuracy,
            sourceDescription: "Core Location"
        )
    }
}

private enum TestRecordingError: Error {
    case failed
}

@MainActor
private final class FakeRecordingLocationProvider: RecordingLocationProviding {
    var lastKnownLocationValue: MapCurrentLocation?
    var lastKnownLocationError: Error?
    var startError: Error?
    var lastKnownLocationRequestCount = 0
    var startRequestCount = 0
    var stopCount = 0

    private var updates: [(@MainActor @Sendable ([MapCurrentLocation]) -> Void)] = []
    private var availabilityChanges: [(@MainActor @Sendable (Bool) -> Void)] = []
    private var failures: [(@MainActor @Sendable (Error) -> Void)] = []

    init(lastKnownLocation: MapCurrentLocation?) {
        self.lastKnownLocationValue = lastKnownLocation
    }

    func lastKnownLocation() async throws -> MapCurrentLocation? {
        lastKnownLocationRequestCount += 1
        if let lastKnownLocationError {
            throw lastKnownLocationError
        }
        return lastKnownLocationValue
    }

    func startRecordingUpdates(
        configuration: RecordingLiveUpdateConfiguration,
        onUpdate: @escaping @MainActor @Sendable ([MapCurrentLocation]) -> Void,
        onAvailabilityChange: @escaping @MainActor @Sendable (Bool) -> Void,
        onFailure: @escaping @MainActor @Sendable (Error) -> Void
    ) throws -> any RecordingLocationSubscription {
        if let startError {
            throw startError
        }
        startRequestCount += 1
        updates.append(onUpdate)
        availabilityChanges.append(onAvailabilityChange)
        failures.append(onFailure)
        return FakeRecordingLocationSubscription { [weak self] in
            self?.stopCount += 1
        }
    }

    func emitUpdate(_ locations: [MapCurrentLocation], subscriptionIndex: Int? = nil) {
        updates[subscriptionIndex ?? (updates.count - 1)](locations)
    }

    func emitAvailability(_ isAvailable: Bool, subscriptionIndex: Int? = nil) {
        availabilityChanges[subscriptionIndex ?? (availabilityChanges.count - 1)](isAvailable)
    }

    func emitFailure(_ error: Error, subscriptionIndex: Int? = nil) {
        failures[subscriptionIndex ?? (failures.count - 1)](error)
    }
}

private final class FakeRecordingLocationSubscription: RecordingLocationSubscription {
    private let onStop: () -> Void

    init(onStop: @escaping () -> Void) {
        self.onStop = onStop
    }

    func stop() {
        onStop()
    }
}
