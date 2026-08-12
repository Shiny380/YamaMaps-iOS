import CoreLocation
import Foundation

struct RecordingLiveUpdateConfiguration: Equatable, Sendable {
    let updateIntervalSeconds: TimeInterval
    let minimumDistanceMeters: Double

    init(
        updateIntervalSeconds: TimeInterval = 1,
        minimumDistanceMeters: Double = 0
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
        onUpdate: @escaping @MainActor @Sendable ([MapCurrentLocation]) -> Void,
        onAvailabilityChange: @escaping @MainActor @Sendable (Bool) -> Void,
        onFailure: @escaping @MainActor @Sendable (Error) -> Void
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
    private var locationSubscriptionGeneration: Int64 = 0
    private var lastLocationCallbackElapsedRealtimeMilliseconds: Int64?
    private var consecutiveSilentStallRestartCount = 0
    private var nextLocationRestartAllowedElapsedRealtimeMilliseconds: Int64 = 0
    var onRecordingStateChange: (() -> Void)?

    init(
        session: RecordingSessionStore,
        locationProvider: any RecordingLocationProviding,
        configuration: RecordingLiveUpdateConfiguration? = nil,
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
        self.configuration = configuration ?? RecordingLiveUpdateConfiguration()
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

    func checkLocationHealth() {
        guard session.currentSnapshot().status == .recording else {
            return
        }

        let now = elapsedRealtimeMilliseconds()
        guard locationSubscription != nil else {
            if now >= nextLocationRestartAllowedElapsedRealtimeMilliseconds {
                ensureLocationUpdates()
            }
            return
        }

        let decision = RecordingLocationRecoveryPolicy.resolve(
            isRecording: true,
            hasSubscription: true,
            lastCallbackElapsedRealtimeMilliseconds: lastLocationCallbackElapsedRealtimeMilliseconds,
            nowElapsedRealtimeMilliseconds: now,
            consecutiveRestartCount: consecutiveSilentStallRestartCount,
            nextRestartAllowedElapsedRealtimeMilliseconds: nextLocationRestartAllowedElapsedRealtimeMilliseconds
        )
        guard case let .restart(nextRestartAllowedElapsedRealtimeMilliseconds) = decision else {
            return
        }

        consecutiveSilentStallRestartCount += 1
        self.nextLocationRestartAllowedElapsedRealtimeMilliseconds = nextRestartAllowedElapsedRealtimeMilliseconds
        stopLocationUpdates()
        ensureLocationUpdates()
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
            guard let location,
                  isSuitableInitialLocation(location) else {
                pauseForInterruption(
                    reason: .locationUnavailable,
                    message: "Unable to get a recent accurate location"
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

        let generation = locationSubscriptionGeneration + 1
        locationSubscriptionGeneration = generation
        do {
            locationSubscription = try locationProvider.startRecordingUpdates(
                configuration: configuration,
                onUpdate: { [weak self] locations in
                    self?.handleLiveLocations(generation: generation, locations: locations)
                },
                onAvailabilityChange: { [weak self] isAvailable in
                    self?.handleLocationAvailability(generation: generation, isAvailable: isAvailable)
                },
                onFailure: { [weak self] error in
                    self?.handleLocationFailure(generation: generation, error: error)
                }
            )
            lastLocationCallbackElapsedRealtimeMilliseconds = elapsedRealtimeMilliseconds()
            isRunning = true
        } catch {
            pauseForInterruption(
                reason: .providerInterrupted,
                message: "Location provider interrupted"
            )
        }
    }

    private func handleLiveLocations(
        generation: Int64,
        locations: [MapCurrentLocation]
    ) {
        guard generation == locationSubscriptionGeneration else {
            return
        }

        lastLocationCallbackElapsedRealtimeMilliseconds = elapsedRealtimeMilliseconds()
        consecutiveSilentStallRestartCount = 0
        nextLocationRestartAllowedElapsedRealtimeMilliseconds = 0
        var acceptedLocation = false
        for location in locations {
            acceptedLocation = handleLocation(location) || acceptedLocation
        }
        if acceptedLocation {
            session.clearRecordingWarning()
        } else if let latestLocation = locations.last,
                  latestLocation.hasUnusableHorizontalAccuracy {
            session.setRecordingWarning("GPS accuracy is poor; recording will continue")
        } else {
            session.clearRecordingWarning()
        }
        onRecordingStateChange?()
    }

    private func handleLocationAvailability(
        generation: Int64,
        isAvailable: Bool
    ) {
        guard generation == locationSubscriptionGeneration else {
            return
        }
        if isAvailable {
            session.clearRecordingWarning()
        } else {
            session.setRecordingWarning("Location temporarily unavailable")
        }
        onRecordingStateChange?()
    }

    private func handleLocationFailure(generation: Int64, error: Error) {
        guard generation == locationSubscriptionGeneration,
              session.currentSnapshot().status == .recording else {
            return
        }

        if let coreLocationError = error as? CLError,
           coreLocationError.code == .denied {
            pauseForInterruption(
                reason: .permissionLost,
                message: "Location permission required to continue recording"
            )
            return
        }

        // Core Location keeps standard updates active for recoverable errors. Retain
        // subscription so location delivery can resume while app is backgrounded.
        // Active-scene health checks replace it only after sustained callback silence.
        session.setRecordingWarning("Location updates interrupted; reconnecting")
        onRecordingStateChange?()
    }

    private func isSuitableInitialLocation(_ location: MapCurrentLocation) -> Bool {
        RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: nil,
            candidatePoint: RecordedTrackPoint(location: location),
            nowEpochMilliseconds: nowEpochMilliseconds()
        )
    }

    private func handleLocation(_ location: MapCurrentLocation) -> Bool {
        let candidatePoint = RecordedTrackPoint(location: location)
        let previousPoint = session.currentSnapshot().points.last
        if RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previousPoint,
            candidatePoint: candidatePoint,
            nowEpochMilliseconds: nowEpochMilliseconds()
        ) {
            session.appendPoint(candidatePoint)
            return true
        }
        return false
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
        onRecordingStateChange?()
    }

    private func stopLocationUpdates() {
        locationSubscriptionGeneration += 1
        locationSubscription?.stop()
        locationSubscription = nil
        isRunning = false
    }
}

private extension MapCurrentLocation {
    var hasUnusableHorizontalAccuracy: Bool {
        guard let horizontalAccuracyMeters else {
            return true
        }
        return !horizontalAccuracyMeters.isFinite ||
            horizontalAccuracyMeters < 0 ||
            horizontalAccuracyMeters > RecordingCapturePolicy.maximumHorizontalAccuracyMeters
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
