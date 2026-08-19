import Foundation

struct MapLocationInteractionState: Equatable, Sendable {
    let locationState: MapLocationState
    let isAwaitingButtonResolution: Bool
    let hasShownUnavailableNotice: Bool
    let hasShownOutsideRegionNotice: Bool

    init(
        locationState: MapLocationState = MapLocationState(),
        isAwaitingButtonResolution: Bool = false,
        hasShownUnavailableNotice: Bool = false,
        hasShownOutsideRegionNotice: Bool = false
    ) {
        self.locationState = locationState
        self.isAwaitingButtonResolution = isAwaitingButtonResolution
        self.hasShownUnavailableNotice = hasShownUnavailableNotice
        self.hasShownOutsideRegionNotice = hasShownOutsideRegionNotice
    }

    func updatingLocationState(_ locationState: MapLocationState) -> MapLocationInteractionState {
        MapLocationInteractionState(
            locationState: locationState,
            isAwaitingButtonResolution: isAwaitingButtonResolution,
            hasShownUnavailableNotice: hasShownUnavailableNotice,
            hasShownOutsideRegionNotice: hasShownOutsideRegionNotice
        )
    }
}

struct MapLocationInteractionResult: Equatable, Sendable {
    let state: MapLocationInteractionState
    let requestsPermission: Bool
    let opensSettings: Bool
    let camera: SavedMapCamera?
    let toastMessage: String?

    init(
        state: MapLocationInteractionState,
        requestsPermission: Bool = false,
        opensSettings: Bool = false,
        camera: SavedMapCamera? = nil,
        toastMessage: String? = nil
    ) {
        self.state = state
        self.requestsPermission = requestsPermission
        self.opensSettings = opensSettings
        self.camera = camera
        self.toastMessage = toastMessage
    }
}

enum MapLocationInteractionPolicy {
    static let outsideRegionMessage = "Location outside this region"
    static let unavailableMessage = "Unable to get your current location"

    static func resolveButtonTap(
        state: MapLocationInteractionState,
        currentCamera: SavedMapCamera?,
        nowUptimeSeconds: TimeInterval,
        activeRegionBounds: RegionBounds?
    ) -> MapLocationInteractionResult {
        switch MapLocationButtonPolicy.resolveAction(
            locationState: state.locationState,
            nowUptimeSeconds: nowUptimeSeconds,
            activeRegionBounds: activeRegionBounds
        ) {
        case .requestPermission:
            return MapLocationInteractionResult(
                state: MapLocationInteractionState(
                    locationState: state.locationState,
                    isAwaitingButtonResolution: true,
                    hasShownUnavailableNotice: state.hasShownUnavailableNotice,
                    hasShownOutsideRegionNotice: state.hasShownOutsideRegionNotice
                ),
                requestsPermission: true
            )
        case .openSettings:
            return MapLocationInteractionResult(state: state, opensSettings: true)
        case .resolveCurrentLocation:
            return resolvePendingButtonActionIfNeeded(
                state: MapLocationInteractionState(
                    locationState: state.locationState,
                    isAwaitingButtonResolution: true,
                    hasShownUnavailableNotice: state.hasShownUnavailableNotice,
                    hasShownOutsideRegionNotice: state.hasShownOutsideRegionNotice
                ),
                currentCamera: currentCamera,
                activeRegionBounds: activeRegionBounds
            )
        case .notifyOutsideRegion:
            return resetTracking(
                state: state,
                toastMessage: outsideRegionMessage,
                hasShownOutsideRegionNotice: true
            )
        case .cycleFollowMode:
            return advanceFollowMode(
                state: state,
                currentCamera: currentCamera,
                clearsAwaitingResolution: true
            )
        }
    }

    static func resolveAuthorizationChange(
        state: MapLocationInteractionState,
        permission: MapLocationPermissionState,
        currentCamera: SavedMapCamera?,
        nowUptimeSeconds: TimeInterval,
        activeRegionBounds: RegionBounds?
    ) -> MapLocationInteractionResult {
        let updatedLocationState = state.locationState.updatingPermission(permission)
        let updatedState = MapLocationInteractionState(
            locationState: updatedLocationState,
            isAwaitingButtonResolution: permission.isAuthorized ? state.isAwaitingButtonResolution : false,
            hasShownUnavailableNotice: state.hasShownUnavailableNotice,
            hasShownOutsideRegionNotice: state.hasShownOutsideRegionNotice
        )
        guard permission.isAuthorized else {
            return MapLocationInteractionResult(state: updatedState)
        }
        return resolvePendingButtonActionIfNeeded(
            state: updatedState,
            currentCamera: currentCamera,
            activeRegionBounds: activeRegionBounds
        )
    }

    static func resolveLocationUpdate(
        state: MapLocationInteractionState,
        location: MapCurrentLocation,
        currentCamera: SavedMapCamera?,
        nowUptimeSeconds: TimeInterval,
        activeRegionBounds: RegionBounds?
    ) -> MapLocationInteractionResult {
        let healthyPassiveLocation = state.locationState.passiveLocation.markingHealthy()
        let updatedLocationState = state.locationState
            .updatingCurrentLocation(location)
            .updatingPassiveLocation(healthyPassiveLocation)

        let insideActiveRegion = MapLocationButtonPolicy.isInsideActiveRegion(
            currentLocation: location,
            activeRegionBounds: activeRegionBounds
        )
        let updatedState = MapLocationInteractionState(
            locationState: updatedLocationState,
            isAwaitingButtonResolution: state.isAwaitingButtonResolution,
            hasShownUnavailableNotice: false,
            hasShownOutsideRegionNotice: insideActiveRegion ? false : state.hasShownOutsideRegionNotice
        )

        if updatedState.isAwaitingButtonResolution {
            return resolvePendingButtonActionIfNeeded(
                state: updatedState,
                currentCamera: currentCamera,
                activeRegionBounds: activeRegionBounds
            )
        }

        guard updatedState.locationState.followMode.isTrackingActive, !insideActiveRegion else {
            return MapLocationInteractionResult(state: updatedState)
        }

        guard !updatedState.hasShownOutsideRegionNotice else {
            return MapLocationInteractionResult(state: updatedState)
        }

        return resetTracking(
            state: updatedState,
            toastMessage: outsideRegionMessage,
            hasShownOutsideRegionNotice: true
        )
    }

    static func resolveLocationFailure(
        state: MapLocationInteractionState
    ) -> MapLocationInteractionResult {
        let failedLocationState = state.locationState
            .updatingPassiveLocation(state.locationState.passiveLocation.markingFailure())
        let isAwaitingLocation = state.isAwaitingButtonResolution || failedLocationState.followMode.isTrackingActive
        let shouldStopTracking = isAwaitingLocation
            && (!failedLocationState.permission.isAuthorized || failedLocationState.currentLocation == nil)
        let shouldNotifyUnavailable = isAwaitingLocation && shouldStopTracking && !state.hasShownUnavailableNotice
        let nextLocationState = shouldStopTracking
            ? failedLocationState.updatingFollowMode(.none)
            : failedLocationState
        return MapLocationInteractionResult(
            state: MapLocationInteractionState(
                locationState: nextLocationState,
                isAwaitingButtonResolution: false,
                hasShownUnavailableNotice: shouldNotifyUnavailable || state.hasShownUnavailableNotice,
                hasShownOutsideRegionNotice: state.hasShownOutsideRegionNotice
            ),
            toastMessage: shouldNotifyUnavailable ? unavailableMessage : nil
        )
    }

    static func resolveTrackingReset(
        state: MapLocationInteractionState
    ) -> MapLocationInteractionResult {
        resetTracking(
            state: state,
            toastMessage: nil,
            hasShownOutsideRegionNotice: false
        )
    }

    private static func resolvePendingButtonActionIfNeeded(
        state: MapLocationInteractionState,
        currentCamera: SavedMapCamera?,
        activeRegionBounds: RegionBounds?
    ) -> MapLocationInteractionResult {
        guard state.isAwaitingButtonResolution,
              let currentLocation = state.locationState.currentLocation,
              currentLocation.isUsableForInitialTracking else {
            return MapLocationInteractionResult(state: state)
        }

        guard MapLocationButtonPolicy.isInsideActiveRegion(
            currentLocation: currentLocation,
            activeRegionBounds: activeRegionBounds
        ) else {
            return resetTracking(
                state: state,
                toastMessage: outsideRegionMessage,
                hasShownOutsideRegionNotice: true
            )
        }

        return advanceFollowMode(
            state: state,
            currentCamera: currentCamera,
            clearsAwaitingResolution: true
        )
    }

    private static func advanceFollowMode(
        state: MapLocationInteractionState,
        currentCamera: SavedMapCamera?,
        clearsAwaitingResolution: Bool
    ) -> MapLocationInteractionResult {
        guard let currentLocation = state.locationState.currentLocation else {
            return MapLocationInteractionResult(state: state)
        }

        let cycleResult = MapFollowModeCyclePolicy.resolveNextState(
            followMode: state.locationState.followMode,
            currentCamera: currentCamera,
            currentLocation: currentLocation
        )
        let nextLocationState = state.locationState.updatingFollowMode(cycleResult.nextFollowMode)
        return MapLocationInteractionResult(
            state: MapLocationInteractionState(
                locationState: nextLocationState,
                isAwaitingButtonResolution: clearsAwaitingResolution ? false : state.isAwaitingButtonResolution,
                hasShownUnavailableNotice: state.hasShownUnavailableNotice,
                hasShownOutsideRegionNotice: false
            ),
            camera: cycleResult.camera
        )
    }

    private static func resetTracking(
        state: MapLocationInteractionState,
        toastMessage: String?,
        hasShownOutsideRegionNotice: Bool
    ) -> MapLocationInteractionResult {
        let nextLocationState = state.locationState.updatingFollowMode(.none)
        return MapLocationInteractionResult(
            state: MapLocationInteractionState(
                locationState: nextLocationState,
                isAwaitingButtonResolution: false,
                hasShownUnavailableNotice: state.hasShownUnavailableNotice,
                hasShownOutsideRegionNotice: hasShownOutsideRegionNotice
            ),
            toastMessage: toastMessage
        )
    }
}
