import Foundation

@MainActor
final class MapSceneCameraListenerBridge {
    private let cameraReferences: MapSceneCameraReferences
    private let currentMapOpenKey: () -> MapOpenKey?
    private let saveCamera: (MapOpenKey, SavedMapCamera) -> Void
    private let followMode: () -> MapFollowMode
    private let currentLocation: () -> MapCurrentLocation?
    private let onTrackingReset: () -> Void

    init(
        cameraReferences: MapSceneCameraReferences,
        currentMapOpenKey: @escaping () -> MapOpenKey?,
        saveCamera: @escaping (MapOpenKey, SavedMapCamera) -> Void,
        followMode: @escaping () -> MapFollowMode = { .none },
        currentLocation: @escaping () -> MapCurrentLocation? = { nil },
        onTrackingReset: @escaping () -> Void = {}
    ) {
        self.cameraReferences = cameraReferences
        self.currentMapOpenKey = currentMapOpenKey
        self.saveCamera = saveCamera
        self.followMode = followMode
        self.currentLocation = currentLocation
        self.onTrackingReset = onTrackingReset
    }

    func handleCameraMove(_ camera: SavedMapCamera) {
        cameraReferences.observedCamera = camera
        cameraReferences.bearingBoxCamera = camera
    }

    func handleCameraIdle(_ camera: SavedMapCamera) {
        cameraReferences.savedCamera = camera
        cameraReferences.observedCamera = camera
        cameraReferences.bearingBoxCamera = camera

        if followMode() == .tracking,
           let currentLocation = currentLocation(),
           !MapTrackingResetPolicy.isCameraTargetFollowingUser(camera: camera, userLocation: currentLocation) {
            onTrackingReset()
        }

        guard let mapOpenKey = currentMapOpenKey() else {
            return
        }
        saveCamera(mapOpenKey, camera)
    }

    func handleGestureMoveBegin() {
        guard followMode().isTrackingActive else {
            return
        }
        onTrackingReset()
    }
}
