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

    @Test func startPausesWhenLastKnownLocationIsUnavailable() async {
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

        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .locationUnavailable)
        #expect(provider.lastKnownLocationRequestCount == 1)
        #expect(provider.startRequestCount == 0)
    }

    @Test func startMarksSessionRecordingAndStartsLiveUpdatesWhenBaselineLocationExists() async {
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
        #expect(provider.lastKnownLocationRequestCount == 1)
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
    }

    @Test func providerFailurePausesDraftWithRequestFailureInterruption() async {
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
            elapsedRealtimeMilliseconds: { 1_500 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        provider.emitFailure(TestRecordingError.failed)
        await Task.yield()

        #expect(session.currentSnapshot().status == .paused)
        #expect(session.currentSnapshot().interruptionReason == .locationRequestFailed)
        #expect(controller.isRunning == false)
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

    private var onUpdate: (@MainActor @Sendable ([MapCurrentLocation]) -> Void)?
    private var onAvailabilityChange: (@MainActor @Sendable (Bool) -> Void)?
    private var onFailure: (@MainActor @Sendable (Error) -> Void)?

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
        self.onUpdate = onUpdate
        self.onAvailabilityChange = onAvailabilityChange
        self.onFailure = onFailure
        return FakeRecordingLocationSubscription { [weak self] in
            self?.stopCount += 1
        }
    }

    func emitUpdate(_ locations: [MapCurrentLocation]) {
        onUpdate?(locations)
    }

    func emitAvailability(_ isAvailable: Bool) {
        onAvailabilityChange?(isAvailable)
    }

    func emitFailure(_ error: Error) {
        onFailure?(error)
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
