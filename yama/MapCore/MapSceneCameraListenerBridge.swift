import Foundation

@MainActor
final class MapSceneCameraListenerBridge {
    private let cameraReferences: MapSceneCameraReferences
    private let currentMapOpenKey: () -> MapOpenKey?
    private let saveCamera: (MapOpenKey, SavedMapCamera) -> Void
    private let isTrackingActive: () -> Bool
    private let onTrackingReset: () -> Void

    init(
        cameraReferences: MapSceneCameraReferences,
        currentMapOpenKey: @escaping () -> MapOpenKey?,
        saveCamera: @escaping (MapOpenKey, SavedMapCamera) -> Void,
        isTrackingActive: @escaping () -> Bool = { false },
        onTrackingReset: @escaping () -> Void = {}
    ) {
        self.cameraReferences = cameraReferences
        self.currentMapOpenKey = currentMapOpenKey
        self.saveCamera = saveCamera
        self.isTrackingActive = isTrackingActive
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

        guard let mapOpenKey = currentMapOpenKey() else {
            return
        }
        saveCamera(mapOpenKey, camera)
    }

    func handleGestureMoveBegin() {
        guard isTrackingActive() else {
            return
        }
        onTrackingReset()
    }
}
