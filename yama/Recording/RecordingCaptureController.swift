import Foundation

struct RecordingLiveUpdateConfiguration: Equatable, Sendable {
    let updateIntervalSeconds: TimeInterval
    let minimumDistanceMeters: Double

    init(
        updateIntervalSeconds: TimeInterval = 0.75,
        minimumDistanceMeters: Double = 2
    ) {
        self.updateIntervalSeconds = updateIntervalSeconds
        self.minimumDistanceMeters = minimumDistanceMeters
    }
}

protocol RecordingLocationSubscription: AnyObject {
    func stop()
}

protocol RecordingLocationProviding: AnyObject {
    func lastKnownLocation() async throws -> MapCurrentLocation?

    func startRecordingUpdates(
        configuration: RecordingLiveUpdateConfiguration,
        onUpdate: @escaping @Sendable ([MapCurrentLocation]) -> Void,
        onAvailabilityChange: @escaping @Sendable (Bool) -> Void,
        onFailure: @escaping @Sendable (Error) -> Void
    ) throws -> any RecordingLocationSubscription
}

@MainActor
final class RecordingCaptureController: RecordingCaptureControlling {
    private let session: RecordingSessionStore
    private let locationProvider: any RecordingLocationProviding
    private let configuration: RecordingLiveUpdateConfiguration
    private let elapsedRealtimeMilliseconds: () -> Int64
    private let nowEpochMilliseconds: () -> Int64
    private let hasLocationPermission: () -> Bool

    private(set) var activeActivationToken: Int64 = 0
    private(set) var isRunning = false

    private var locationSubscription: (any RecordingLocationSubscription)?

    init(
        session: RecordingSessionStore,
        locationProvider: any RecordingLocationProviding,
        configuration: RecordingLiveUpdateConfiguration = RecordingLiveUpdateConfiguration(),
        elapsedRealtimeMilliseconds: @escaping () -> Int64 = {
            Int64(ProcessInfo.processInfo.systemUptime * 1_000)
        },
        nowEpochMilliseconds: @escaping () -> Int64 = {
            Int64(Date().timeIntervalSince1970 * 1_000)
        },
        hasLocationPermission: @escaping () -> Bool
    ) {
        self.session = session
        self.locationProvider = locationProvider
        self.configuration = configuration
        self.elapsedRealtimeMilliseconds = elapsedRealtimeMilliseconds
        self.nowEpochMilliseconds = nowEpochMilliseconds
        self.hasLocationPermission = hasLocationPermission
    }

    func start() async {
        await activateRecording { [session] now in
            session.start(nowElapsedRealtimeMilliseconds: now)
        }
    }

    func resume() async {
        await activateRecording { [session] now in
            session.resume(nowElapsedRealtimeMilliseconds: now)
        }
    }

    func pause() {
        activeActivationToken += 1
        session.pause(nowElapsedRealtimeMilliseconds: elapsedRealtimeMilliseconds())
        stopLocationUpdates()
    }

    func stop() {
        activeActivationToken += 1
        session.pause(nowElapsedRealtimeMilliseconds: elapsedRealtimeMilliseconds())
        stopLocationUpdates()
    }

    func syncWithSession() {
        if session.currentSnapshot().status == .recording {
            ensureLocationUpdates()
        } else {
            stopLocationUpdates()
        }
    }

    private func activateRecording(
        onRecordingActivated: @escaping @MainActor (Int64) -> Void
    ) async {
        activeActivationToken += 1
        let activationToken = activeActivationToken

        guard hasLocationPermission() else {
            pauseForInterruption(
                reason: .permissionLost,
                message: "Location permission required to continue recording"
            )
            return
        }

        do {
            let location = try await locationProvider.lastKnownLocation()
            guard activationToken == activeActivationToken else {
                return
            }
            guard hasLocationPermission() else {
                pauseForInterruption(
                    reason: .permissionLost,
                    message: "Location permission was revoked"
                )
                return
            }
            guard location != nil else {
                pauseForInterruption(
                    reason: .locationUnavailable,
                    message: "Unable to get your current location"
                )
                return
            }

            onRecordingActivated(elapsedRealtimeMilliseconds())
            ensureLocationUpdates()
        } catch {
            guard activationToken == activeActivationToken else {
                return
            }
            pauseForInterruption(
                reason: .locationUnavailable,
                message: "Unable to get your current location"
            )
        }
    }

    private func ensureLocationUpdates() {
        guard locationSubscription == nil else {
            return
        }

        do {
            locationSubscription = try locationProvider.startRecordingUpdates(
                configuration: configuration,
                onUpdate: { [weak self] locations in
                    Task { @MainActor in
                        self?.handleLiveLocations(locations)
                    }
                },
                onAvailabilityChange: { [weak self] isAvailable in
                    Task { @MainActor in
                        self?.handleLocationAvailability(isAvailable)
                    }
                },
                onFailure: { [weak self] _ in
                    Task { @MainActor in
                        self?.pauseForInterruption(
                            reason: .locationRequestFailed,
                            message: "Location updates failed to start"
                        )
                    }
                }
            )
            isRunning = true
        } catch {
            pauseForInterruption(
                reason: .providerInterrupted,
                message: "Location provider interrupted"
            )
        }
    }

    private func handleLiveLocations(_ locations: [MapCurrentLocation]) {
        do {
            session.clearRecordingWarning()
            for location in locations {
                handleLocation(location)
            }
        } catch {
            pauseForInterruption(
                reason: .providerCallbackFailed,
                message: "Location callback failed"
            )
        }
    }

    private func handleLocationAvailability(_ isAvailable: Bool) {
        if isAvailable {
            session.clearRecordingWarning()
        } else {
            session.setRecordingWarning("Location temporarily unavailable")
        }
    }

    private func handleLocation(_ location: MapCurrentLocation) {
        let candidatePoint = RecordedTrackPoint(location: location)
        let previousPoint = session.currentSnapshot().points.last
        if RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previousPoint,
            candidatePoint: candidatePoint,
            nowEpochMilliseconds: nowEpochMilliseconds()
        ) {
            session.appendPoint(candidatePoint)
        }
    }

    private func pauseForInterruption(
        reason: RecordingInterruptionReason,
        message: String
    ) {
        if session.currentSnapshot().status != .idle {
            session.pause(
                nowElapsedRealtimeMilliseconds: elapsedRealtimeMilliseconds(),
                interruptionReason: reason,
                interruptionMessage: message
            )
        }
        stopLocationUpdates()
    }

    private func stopLocationUpdates() {
        locationSubscription?.stop()
        locationSubscription = nil
        isRunning = false
    }
}

private extension RecordedTrackPoint {
    init(location: MapCurrentLocation) {
        self.init(
            latitude: location.latitude,
            longitude: location.longitude,
            timeEpochMilliseconds: Int64(location.timestamp.timeIntervalSince1970 * 1_000),
            elevationMeters: location.altitudeMeters,
            speedMetersPerSecond: location.speedMetersPerSecond,
            bearingDegrees: location.courseDegrees,
            horizontalAccuracyMeters: location.horizontalAccuracyMeters,
            verticalAccuracyMeters: nil
        )
    }
}
