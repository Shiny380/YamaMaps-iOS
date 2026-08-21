import CoreLocation
import Foundation
import OSLog

private let maximumBarometricSampleAgeSeconds: TimeInterval = 5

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
    private let barometricAltitudeProvider: any RecordingBarometricAltitudeProviding
    private let configuration: RecordingLiveUpdateConfiguration
    private let elapsedRealtimeMilliseconds: () -> Int64
    private let nowEpochMilliseconds: () -> Int64
    private let hasLocationPermission: () -> Bool
    private let logger = Logger(subsystem: "com.dmcdev.yama", category: "Recording")

    private(set) var isRunning = false

    private var isAwaitingFirstAcceptedLocation = false

    private var locationSubscription: (any RecordingLocationSubscription)?
    private var barometricAltitudeSubscription: (any RecordingBarometricAltitudeSubscription)?
    private var barometricAltitudeSubscriptionGeneration: Int64 = 0
    private var latestBarometricAltitudeSample: RecordingBarometricAltitudeSample?
    private var isAwaitingFreshBarometricAltitude = true
    private var barometricAltitudeFailureMessage: String?
    private var barometricAltitudeOffsetMeters = 0.0
    private var barometricAltitudeFilter = RollingMedianElevationFilter()
    private var lastBarometricRelativeAltitudeMeters: Double?
    private var needsBarometricAltitudeOffsetInitialization = true
    private var demElevationProvider: ((MapCurrentLocation) -> Double?)?
    private var locationSubscriptionGeneration: Int64 = 0
    private var lastLocationCallbackElapsedRealtimeMilliseconds: Int64?
    private var consecutiveSilentStallRestartCount = 0
    private var nextLocationRestartAllowedElapsedRealtimeMilliseconds: Int64 = 0
    var onRecordingStateChange: (() -> Void)?

    init(
        session: RecordingSessionStore,
        locationProvider: any RecordingLocationProviding,
        barometricAltitudeProvider: (any RecordingBarometricAltitudeProviding)? = nil,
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
        self.barometricAltitudeProvider = barometricAltitudeProvider ?? CoreMotionRecordingBarometricAltitudeProvider()
        self.configuration = configuration ?? RecordingLiveUpdateConfiguration()
        self.elapsedRealtimeMilliseconds = elapsedRealtimeMilliseconds
        self.nowEpochMilliseconds = nowEpochMilliseconds
        self.hasLocationPermission = hasLocationPermission
    }

    func setDEMElevationProvider(_ provider: @escaping (MapCurrentLocation) -> Double?) {
        demElevationProvider = provider
    }

    func start() async {
        resetBarometricAltitudeState()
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
        isAwaitingFirstAcceptedLocation = false
        session.pause(nowElapsedRealtimeMilliseconds: elapsedRealtimeMilliseconds())
        stopRecordingUpdates()
    }

    func stop() {
        isAwaitingFirstAcceptedLocation = false
        session.pause(nowElapsedRealtimeMilliseconds: elapsedRealtimeMilliseconds())
        stopRecordingUpdates()
    }

    func syncWithSession() {
        if session.currentSnapshot().status == .recording {
            ensureBarometricAltitudeUpdates()
            ensureLocationUpdates()
        } else {
            stopRecordingUpdates()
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
        guard hasLocationPermission() else {
            pauseForInterruption(
                reason: .permissionLost,
                message: "Location permission required to continue recording"
            )
            return
        }

        isAwaitingFirstAcceptedLocation = session.currentSnapshot().points.isEmpty
        onRecordingActivated(elapsedRealtimeMilliseconds())
        if isAwaitingFirstAcceptedLocation {
            session.setRecordingWarning("Waiting for an accurate location update")
        }
        ensureBarometricAltitudeUpdates()
        ensureLocationUpdates()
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

        let nowElapsedRealtimeMilliseconds = elapsedRealtimeMilliseconds()
        lastLocationCallbackElapsedRealtimeMilliseconds = nowElapsedRealtimeMilliseconds
        consecutiveSilentStallRestartCount = 0
        nextLocationRestartAllowedElapsedRealtimeMilliseconds = 0
        var acceptedLocation = false
        for location in locations {
            acceptedLocation = handleLocation(location) || acceptedLocation
        }
        if acceptedLocation {
            isAwaitingFirstAcceptedLocation = false
            if let barometricAltitudeFailureMessage {
                session.setRecordingWarning(barometricAltitudeFailureMessage)
            } else if isAwaitingFreshBarometricAltitude {
                session.setRecordingWarning("Waiting for fresh barometer data")
            } else if session.currentSnapshot().elevationCalibration == nil {
                session.setRecordingWarning("Waiting for elevation calibration")
            } else {
                session.clearRecordingWarning()
            }
        } else if let latestLocation = locations.last,
                  latestLocation.hasUnusableHorizontalAccuracy {
            session.setRecordingWarning("GPS accuracy is poor; recording will continue")
        } else if isAwaitingFirstAcceptedLocation {
            session.setRecordingWarning("Waiting for an accurate location update")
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
        if isAvailable, isAwaitingFirstAcceptedLocation {
            session.setRecordingWarning("Waiting for an accurate location update")
        } else if isAvailable {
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

    private func handleLocation(_ location: MapCurrentLocation) -> Bool {
        let barometricRelativeAltitudeMeters = freshBarometricRelativeAltitude(for: location)
        let previousPoint = session.currentSnapshot().points.last
        let policyCandidatePoint = RecordedTrackPoint(
            location: location,
            elevationMeters: nil,
            barometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters
        )
        guard RecordingCapturePolicy.shouldRecordPoint(
            previousPoint: previousPoint,
            candidatePoint: policyCandidatePoint,
            nowEpochMilliseconds: nowEpochMilliseconds()
        ) else {
            return false
        }
        isAwaitingFreshBarometricAltitude = barometricRelativeAltitudeMeters == nil

        let calibration = resolveElevationCalibration(
            location: location,
            barometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters
        )
        session.appendPoint(
            RecordedTrackPoint(
                location: location,
                elevationMeters: calibration?.elevationMeters(
                    forBarometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters
                ),
                barometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters
            )
        )
        return true
    }

    private func resolveElevationCalibration(
        location: MapCurrentLocation,
        barometricRelativeAltitudeMeters: Double?
    ) -> RecordingElevationCalibration? {
        let snapshot = session.currentSnapshot()
        if let calibration = snapshot.elevationCalibration {
            return calibration
        }
        guard let barometricRelativeAltitudeMeters,
              let calibration = resolveRecordingElevationCalibration(
                demElevationMeters: demElevationProvider?(location),
                gpsElevationMeters: location.altitudeMeters,
                gpsVerticalAccuracyMeters: location.verticalAccuracyMeters,
                firstBarometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters
              ) else {
            return nil
        }
        session.applyElevationCalibration(calibration)
        return calibration
    }

    private func pauseForInterruption(
        reason: RecordingInterruptionReason,
        message: String
    ) {
        isAwaitingFirstAcceptedLocation = false
        session.clearRecordingWarning()
        if session.currentSnapshot().status != .idle {
            session.pause(
                nowElapsedRealtimeMilliseconds: elapsedRealtimeMilliseconds(),
                interruptionReason: reason,
                interruptionMessage: message
            )
        }
        stopRecordingUpdates()
        onRecordingStateChange?()
    }

    private func ensureBarometricAltitudeUpdates() {
        guard barometricAltitudeSubscription == nil else {
            return
        }

        let generation = barometricAltitudeSubscriptionGeneration + 1
        barometricAltitudeSubscriptionGeneration = generation
        do {
            barometricAltitudeSubscription = try barometricAltitudeProvider.startUpdates(
                onUpdate: { [weak self] sample in
                    self?.handleBarometricAltitudeSample(generation: generation, sample: sample)
                },
                onFailure: { [weak self] _ in
                    self?.handleBarometricAltitudeFailure(generation: generation)
                }
            )
        } catch {
            latestBarometricAltitudeSample = nil
        }
    }

    private func handleBarometricAltitudeSample(
        generation: Int64,
        sample: RecordingBarometricAltitudeSample
    ) {
        guard generation == barometricAltitudeSubscriptionGeneration,
              sample.relativeAltitudeMeters.isFinite,
              sample.timestampUptimeSeconds.isFinite else {
            return
        }
        barometricAltitudeFailureMessage = nil

        if needsBarometricAltitudeOffsetInitialization {
            barometricAltitudeOffsetMeters = lastBarometricRelativeAltitudeMeters.map {
                $0 - sample.relativeAltitudeMeters
            } ?? 0
            needsBarometricAltitudeOffsetInitialization = false
        }

        let activityRelativeAltitudeMeters = sample.relativeAltitudeMeters + barometricAltitudeOffsetMeters
        let filteredRelativeAltitudeMeters = barometricAltitudeFilter.filter(activityRelativeAltitudeMeters)
        latestBarometricAltitudeSample = RecordingBarometricAltitudeSample(
            relativeAltitudeMeters: filteredRelativeAltitudeMeters,
            timestampUptimeSeconds: sample.timestampUptimeSeconds
        )
        lastBarometricRelativeAltitudeMeters = filteredRelativeAltitudeMeters
    }

    private func handleBarometricAltitudeFailure(generation: Int64) {
        guard generation == barometricAltitudeSubscriptionGeneration else {
            return
        }
        latestBarometricAltitudeSample = nil
        barometricAltitudeFailureMessage = "Barometer error; elevation stats paused"
        session.setRecordingWarning(barometricAltitudeFailureMessage ?? "")
        onRecordingStateChange?()
    }

    private func freshBarometricRelativeAltitude(for location: MapCurrentLocation) -> Double? {
        guard let sample = latestBarometricAltitudeSample,
              let locationUptimeSeconds = location.capturedAtUptimeSeconds else {
            return nil
        }
        let timestampDifferenceSeconds = abs(sample.timestampUptimeSeconds - locationUptimeSeconds)
        guard timestampDifferenceSeconds <= maximumBarometricSampleAgeSeconds else {
            logger.notice(
                "Rejected stale barometer sample: sample uptime \(sample.timestampUptimeSeconds, privacy: .public), location uptime \(locationUptimeSeconds, privacy: .public), difference \(timestampDifferenceSeconds, privacy: .public)"
            )
            return nil
        }
        return sample.relativeAltitudeMeters
    }

    private func stopRecordingUpdates() {
        stopLocationUpdates()
        stopBarometricAltitudeUpdates()
    }

    private func stopBarometricAltitudeUpdates() {
        barometricAltitudeSubscriptionGeneration += 1
        barometricAltitudeSubscription?.stop()
        barometricAltitudeSubscription = nil
        latestBarometricAltitudeSample = nil
        barometricAltitudeFilter.reset()
        isAwaitingFreshBarometricAltitude = true
        barometricAltitudeFailureMessage = nil
        needsBarometricAltitudeOffsetInitialization = true
    }

    private func resetBarometricAltitudeState() {
        stopBarometricAltitudeUpdates()
        barometricAltitudeOffsetMeters = 0
        lastBarometricRelativeAltitudeMeters = nil
        needsBarometricAltitudeOffsetInitialization = true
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
    init(
        location: MapCurrentLocation,
        elevationMeters: Double?,
        barometricRelativeAltitudeMeters: Double?
    ) {
        self.init(
            latitude: location.latitude,
            longitude: location.longitude,
            timeEpochMilliseconds: Int64(location.timestamp.timeIntervalSince1970 * 1_000),
            elevationMeters: elevationMeters,
            barometricRelativeAltitudeMeters: barometricRelativeAltitudeMeters,
            speedMetersPerSecond: location.speedMetersPerSecond,
            bearingDegrees: location.courseDegrees,
            horizontalAccuracyMeters: location.horizontalAccuracyMeters,
            verticalAccuracyMeters: location.verticalAccuracyMeters
        )
    }
}
