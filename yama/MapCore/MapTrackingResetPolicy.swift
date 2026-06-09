import Foundation

struct MapPassiveTrackingUpdateDecision: Equatable, Sendable {
    let shouldResetTracking: Bool
    let shouldNotifyOutsideRegion: Bool
}

struct MapPassiveLocationFailureDecision: Equatable, Sendable {
    let shouldResetTracking: Bool
    let shouldNotifyUnavailable: Bool
}

enum MapTrackingResetPolicy {
    static let cameraTrackingLocationEpsilon = 0.000001

    static func isCameraTargetFollowingUser(
        camera: SavedMapCamera,
        userLocation: MapCurrentLocation,
        epsilon: Double = cameraTrackingLocationEpsilon
    ) -> Bool {
        let latitudeDelta = abs(camera.latitude - userLocation.latitude)
        let longitudeDelta = abs(camera.longitude - userLocation.longitude)
        return latitudeDelta < epsilon && longitudeDelta < epsilon
    }

    static func isCameraTargetFollowingCamera(
        camera: SavedMapCamera,
        targetCamera: SavedMapCamera,
        epsilon: Double = cameraTrackingLocationEpsilon
    ) -> Bool {
        let latitudeDelta = abs(camera.latitude - targetCamera.latitude)
        let longitudeDelta = abs(camera.longitude - targetCamera.longitude)
        return latitudeDelta < epsilon && longitudeDelta < epsilon
    }

    static func resolvePassiveTrackingUpdateDecision(
        isTrackingActive: Bool,
        isUserInsideActiveRegion: Bool,
        hasShownOutsideRegionNotice: Bool
    ) -> MapPassiveTrackingUpdateDecision {
        switch (isTrackingActive, isUserInsideActiveRegion, hasShownOutsideRegionNotice) {
        case (false, _, _), (_, true, _):
            return MapPassiveTrackingUpdateDecision(
                shouldResetTracking: false,
                shouldNotifyOutsideRegion: false
            )
        case (true, false, true):
            return MapPassiveTrackingUpdateDecision(
                shouldResetTracking: false,
                shouldNotifyOutsideRegion: false
            )
        case (true, false, false):
            return MapPassiveTrackingUpdateDecision(
                shouldResetTracking: true,
                shouldNotifyOutsideRegion: true
            )
        }
    }

    static func resolvePassiveLocationFailureDecision(
        isTrackingActive: Bool,
        hasShownUnavailableNotice: Bool
    ) -> MapPassiveLocationFailureDecision {
        if !isTrackingActive {
            return MapPassiveLocationFailureDecision(
                shouldResetTracking: false,
                shouldNotifyUnavailable: false
            )
        }
        return MapPassiveLocationFailureDecision(
            shouldResetTracking: true,
            shouldNotifyUnavailable: !hasShownUnavailableNotice
        )
    }
}
