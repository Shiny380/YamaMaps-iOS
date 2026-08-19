import Foundation

enum MapLocationButtonAction: Equatable, Sendable {
    case requestPermission
    case openSettings
    case resolveCurrentLocation
    case notifyOutsideRegion
    case cycleFollowMode
}

enum MapLocationButtonPolicy {
    static func resolveAction(
        locationState: MapLocationState,
        nowUptimeSeconds: TimeInterval,
        activeRegionBounds: RegionBounds?
    ) -> MapLocationButtonAction {
        guard locationState.hasPermission else {
            return locationState.permission.canRequestAuthorization ? .requestPermission : .openSettings
        }
        guard let currentLocation = locationState.currentLocation,
              currentLocation.isFresh(nowUptimeSeconds: nowUptimeSeconds) else {
            return .resolveCurrentLocation
        }
        guard isInsideActiveRegion(currentLocation: currentLocation, activeRegionBounds: activeRegionBounds) else {
            return .notifyOutsideRegion
        }
        return .cycleFollowMode
    }

    static func isInsideActiveRegion(
        currentLocation: MapCurrentLocation,
        activeRegionBounds: RegionBounds?
    ) -> Bool {
        guard let activeRegionBounds else {
            return true
        }
        return activeRegionBounds.contains(
            latitude: currentLocation.latitude,
            longitude: currentLocation.longitude
        )
    }
}
