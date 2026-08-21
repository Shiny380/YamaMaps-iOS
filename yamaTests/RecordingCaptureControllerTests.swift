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

    @Test func acceptedPointWarnsWhileFreshBarometerDataIsPending() async {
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
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for fresh barometer data")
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

    @Test func acceptedPointStoresFreshBarometricRelativeAltitude() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )

        await controller.start()
        #expect(altimeterProvider.startRequestCount == 1)
        altimeterProvider.emit(relativeAltitudeMeters: 12.5, timestampUptimeSeconds: 19)
        provider.emitUpdate([location(accuracy: 5, timestamp: 20)])

        #expect(session.currentSnapshot().points.first?.barometricRelativeAltitudeMeters == 12.5)

        controller.pause()
        #expect(altimeterProvider.stopCount == 1)
    }

    @Test func recordingUsesMedianFilteredBarometerAltitude() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )
        controller.setDEMElevationProvider { _ in 1_000 }

        await controller.start()
        altimeterProvider.emit(relativeAltitudeMeters: 0, timestampUptimeSeconds: 10)
        provider.emitUpdate([location(accuracy: 5, timestamp: 10)])
        altimeterProvider.emit(relativeAltitudeMeters: 10, timestampUptimeSeconds: 11)
        provider.emitUpdate([location(accuracy: 5, timestamp: 11)])
        altimeterProvider.emit(relativeAltitudeMeters: 0, timestampUptimeSeconds: 12)
        provider.emitUpdate([location(accuracy: 5, timestamp: 12)])

        let points = session.currentSnapshot().points
        #expect(points.map(\.barometricRelativeAltitudeMeters) == [0, 5, 0])
        #expect(points.map(\.elevationMeters) == [1_000, 1_005, 1_000])
    }

    @Test func staleBarometricSampleDoesNotFabricateRelativeAltitude() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )

        await controller.start()
        altimeterProvider.emit(relativeAltitudeMeters: 12.5, timestampUptimeSeconds: 14)
        provider.emitUpdate([location(accuracy: 5, timestamp: 20)])

        #expect(session.currentSnapshot().points.first?.barometricRelativeAltitudeMeters == nil)
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for fresh barometer data")
    }

    @Test func barometerFailureShowsWarningAndValidSampleRecovers() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )
        controller.setDEMElevationProvider { _ in 1_000 }

        await controller.start()
        altimeterProvider.emitFailure(TestRecordingError.failed)

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().recordingWarningMessage == "Barometer error; elevation stats paused")

        altimeterProvider.emit(relativeAltitudeMeters: 5, timestampUptimeSeconds: 10)
        provider.emitUpdate([location(accuracy: 5, timestamp: 10)])

        #expect(session.currentSnapshot().elevationCalibration?.source == .dem)
        #expect(session.currentSnapshot().recordingWarningMessage == nil)
    }

    @Test func resumeNormalizesBarometerStreamReset() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )

        await controller.start()
        altimeterProvider.emit(relativeAltitudeMeters: 5, timestampUptimeSeconds: 10)
        provider.emitUpdate([location(accuracy: 5, timestamp: 10)])
        controller.pause()

        await controller.resume()
        altimeterProvider.emit(relativeAltitudeMeters: 2, timestampUptimeSeconds: 20)
        provider.emitUpdate([location(accuracy: 5, timestamp: 20)])

        #expect(altimeterProvider.startRequestCount == 2)
        #expect(session.currentSnapshot().points.map(\.barometricRelativeAltitudeMeters) == [5, 5])
    }

    @Test func resumedRecordingIgnoresStoppedBarometerStreamCallbacks() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )

        await controller.start()
        altimeterProvider.emit(relativeAltitudeMeters: 5, timestampUptimeSeconds: 10)
        provider.emitUpdate([location(accuracy: 5, timestamp: 10)])
        controller.pause()

        await controller.resume()
        altimeterProvider.emitFromStartRequest(
            0,
            relativeAltitudeMeters: 100,
            timestampUptimeSeconds: 20
        )
        provider.emitUpdate([location(accuracy: 5, timestamp: 20)])

        #expect(session.currentSnapshot().points.map(\.barometricRelativeAltitudeMeters) == [5, nil])
    }

    @Test func recordingUsesFrozenDEMBaselineForBarometricElevation() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )
        var demQueryCount = 0
        controller.setDEMElevationProvider { _ in
            demQueryCount += 1
            return 1_000
        }

        await controller.start()
        altimeterProvider.emit(relativeAltitudeMeters: 5, timestampUptimeSeconds: 10)
        provider.emitUpdate([location(accuracy: 5, timestamp: 10, altitude: 1_010, verticalAccuracy: 5)])
        altimeterProvider.emit(relativeAltitudeMeters: 8, timestampUptimeSeconds: 20)
        provider.emitUpdate([location(accuracy: 5, timestamp: 20, altitude: 950, verticalAccuracy: 5)])

        let snapshot = session.currentSnapshot()
        #expect(snapshot.elevationCalibration?.source == .dem)
        #expect(snapshot.points.map(\.elevationMeters) == [1_000, 1_001.5])
        #expect(demQueryCount == 1)
    }

    @Test func recordingWaitsForAccurateGPSFallbackBeforeFreezingElevation() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        let controller = makeController(
            session: session,
            provider: provider,
            altimeterProvider: altimeterProvider
        )
        controller.setDEMElevationProvider { _ in nil }

        await controller.start()
        altimeterProvider.emit(relativeAltitudeMeters: 5, timestampUptimeSeconds: 10)
        provider.emitUpdate([location(accuracy: 5, timestamp: 10, altitude: 900, verticalAccuracy: 11)])

        #expect(session.currentSnapshot().status == .recording)
        #expect(session.currentSnapshot().elevationCalibration == nil)
        #expect(session.currentSnapshot().recordingWarningMessage == "Waiting for elevation calibration")
        #expect(session.currentSnapshot().points.map(\.elevationMeters) == [nil])

        altimeterProvider.emit(relativeAltitudeMeters: 8, timestampUptimeSeconds: 20)
        provider.emitUpdate([location(accuracy: 5, timestamp: 20, altitude: 1_000, verticalAccuracy: 5)])

        let snapshot = session.currentSnapshot()
        #expect(snapshot.elevationCalibration?.source == .gps)
        #expect(snapshot.recordingWarningMessage == nil)
        #expect(snapshot.points.map(\.elevationMeters) == [998.5, 1_000])
    }

    @Test func locationHealthRestartKeepsBarometerStreamRunning() async {
        let session = RecordingSessionStore()
        session.ensureDraft(regionMetadata: nil)
        let provider = FakeRecordingLocationProvider(lastKnownLocation: baselineLocation())
        let altimeterProvider = FakeRecordingBarometricAltitudeProvider()
        var now: Int64 = 1_000
        let controller = RecordingCaptureController(
            session: session,
            locationProvider: provider,
            barometricAltitudeProvider: altimeterProvider,
            elapsedRealtimeMilliseconds: { now },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )

        await controller.start()
        now = 31_000
        controller.checkLocationHealth()

        #expect(provider.startRequestCount == 2)
        #expect(altimeterProvider.startRequestCount == 1)
        #expect(altimeterProvider.stopCount == 0)
    }

    private func makeController(
        session: RecordingSessionStore,
        provider: FakeRecordingLocationProvider,
        altimeterProvider: (any RecordingBarometricAltitudeProviding)? = nil
    ) -> RecordingCaptureController {
        RecordingCaptureController(
            session: session,
            locationProvider: provider,
            barometricAltitudeProvider: altimeterProvider ?? FakeRecordingBarometricAltitudeProvider(),
            elapsedRealtimeMilliseconds: { 1_000 },
            nowEpochMilliseconds: { 20_000 },
            hasLocationPermission: { true }
        )
    }

    private func baselineLocation() -> MapCurrentLocation {
        location(accuracy: 5, timestamp: 10)
    }

    private func location(
        accuracy: Double,
        timestamp: TimeInterval,
        altitude: Double? = nil,
        verticalAccuracy: Double? = nil
    ) -> MapCurrentLocation {
        MapCurrentLocation(
            latitude: -36,
            longitude: 148,
            timestamp: Date(timeIntervalSince1970: timestamp),
            capturedAtUptimeSeconds: timestamp,
            horizontalAccuracyMeters: accuracy,
            verticalAccuracyMeters: verticalAccuracy,
            altitudeMeters: altitude,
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

@MainActor
private final class FakeRecordingBarometricAltitudeProvider: RecordingBarometricAltitudeProviding {
    var startRequestCount = 0
    var stopCount = 0
    private var updates: [(@MainActor @Sendable (RecordingBarometricAltitudeSample) -> Void)] = []
    private var failures: [(@MainActor @Sendable (Error) -> Void)] = []

    func startUpdates(
        onUpdate: @escaping @MainActor @Sendable (RecordingBarometricAltitudeSample) -> Void,
        onFailure: @escaping @MainActor @Sendable (Error) -> Void
    ) throws -> any RecordingBarometricAltitudeSubscription {
        startRequestCount += 1
        updates.append(onUpdate)
        failures.append(onFailure)
        return FakeRecordingBarometricAltitudeSubscription { [weak self] in
            self?.stopCount += 1
        }
    }

    func emit(relativeAltitudeMeters: Double, timestampUptimeSeconds: TimeInterval) {
        updates.last?(
            RecordingBarometricAltitudeSample(
                relativeAltitudeMeters: relativeAltitudeMeters,
                timestampUptimeSeconds: timestampUptimeSeconds
            )
        )
    }

    func emitFromStartRequest(
        _ index: Int,
        relativeAltitudeMeters: Double,
        timestampUptimeSeconds: TimeInterval
    ) {
        updates[index](
            RecordingBarometricAltitudeSample(
                relativeAltitudeMeters: relativeAltitudeMeters,
                timestampUptimeSeconds: timestampUptimeSeconds
            )
        )
    }

    func emitFailure(_ error: Error) {
        failures.last?(error)
    }
}

@MainActor
private final class FakeRecordingBarometricAltitudeSubscription: RecordingBarometricAltitudeSubscription {
    private var onStop: (() -> Void)?

    init(onStop: @escaping () -> Void) {
        self.onStop = onStop
    }

    func stop() {
        onStop?()
        onStop = nil
    }
}
