import Foundation

enum RecordingEntryGuardResult: Equatable, Sendable {
    case noActiveRegion
    case allowExistingDraft
    case requiresLocationCheck
}

enum ActiveRegionLocationValidationResult: Equatable, Sendable {
    case `continue`
    case cancelOutsideActiveRegion
    case locationUnavailable
}

enum RecordingEntryOutcome: Equatable, Sendable {
    case blockedNoActiveRegion
    case requestLocationPermission
    case enterRecordSession
    case notifyOutsideRegion
    case notifyLocationUnavailable
}

protocol RecordingCurrentLocationResolving: AnyObject {
    func resolveCurrentLocation() async throws -> MapCurrentLocation?
}

func resolveRecordingEntryGuard(
    hasActiveRegion: Bool,
    hasRecordingDraft: Bool
) -> RecordingEntryGuardResult {
    switch (hasActiveRegion, hasRecordingDraft) {
    case (false, _):
        .noActiveRegion
    case (true, true):
        .allowExistingDraft
    case (true, false):
        .requiresLocationCheck
    }
}

func resolveActiveRegionLocationValidationResult(
    hasResolvedLocation: Bool,
    isUserInsideActiveRegion: Bool
) -> ActiveRegionLocationValidationResult {
    switch (hasResolvedLocation, isUserInsideActiveRegion) {
    case (false, _):
        .locationUnavailable
    case (true, false):
        .cancelOutsideActiveRegion
    case (true, true):
        .continue
    }
}

@MainActor
final class RecordingEntryService {
    private let currentLocationResolver: any RecordingCurrentLocationResolving
    private let nowUptimeSeconds: @Sendable () -> TimeInterval

    init(
        currentLocationResolver: any RecordingCurrentLocationResolving,
        nowUptimeSeconds: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.currentLocationResolver = currentLocationResolver
        self.nowUptimeSeconds = nowUptimeSeconds
    }

    func beginRouteRecordingForActiveRegion(
        hasActiveRegion: Bool,
        sessionSnapshot: RecordingSessionSnapshot,
        locationState: MapLocationState,
        activeRegionBounds: RegionBounds?
    ) async -> RecordingEntryOutcome {
        switch resolveRecordingEntryGuard(
            hasActiveRegion: hasActiveRegion,
            hasRecordingDraft: sessionSnapshot.hasDraft
        ) {
        case .noActiveRegion:
            return .blockedNoActiveRegion
        case .allowExistingDraft:
            return .enterRecordSession
        case .requiresLocationCheck:
            break
        }

        guard locationState.hasPermission else {
            return .requestLocationPermission
        }

        if let currentLocation = locationState.currentLocation,
           currentLocation.isFresh(nowUptimeSeconds: nowUptimeSeconds()) {
            return validateResolvedLocation(
                currentLocation,
                activeRegionBounds: activeRegionBounds
            )
        }

        let resolvedLocation = try? await currentLocationResolver.resolveCurrentLocation()
        return validateResolvedLocation(
            resolvedLocation,
            activeRegionBounds: activeRegionBounds
        )
    }

    private func validateResolvedLocation(
        _ resolvedLocation: MapCurrentLocation?,
        activeRegionBounds: RegionBounds?
    ) -> RecordingEntryOutcome {
        let usableLocation = resolvedLocation?.takeIfFresh(nowUptimeSeconds: nowUptimeSeconds())
        let isInsideActiveRegion = usableLocation.map {
            MapLocationButtonPolicy.isInsideActiveRegion(
                currentLocation: $0,
                activeRegionBounds: activeRegionBounds
            )
        } == true

        switch resolveActiveRegionLocationValidationResult(
            hasResolvedLocation: usableLocation != nil,
            isUserInsideActiveRegion: isInsideActiveRegion
        ) {
        case .continue:
            return .enterRecordSession
        case .cancelOutsideActiveRegion:
            return .notifyOutsideRegion
        case .locationUnavailable:
            return .notifyLocationUnavailable
        }
    }
}

private extension MapCurrentLocation {
    func takeIfFresh(nowUptimeSeconds: TimeInterval) -> MapCurrentLocation? {
        isFresh(nowUptimeSeconds: nowUptimeSeconds) ? self : nil
    }
}
