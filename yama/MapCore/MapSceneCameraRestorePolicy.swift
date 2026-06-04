import Foundation

let defaultMapSceneCamera = SavedMapCamera(
    latitude: -36.4560494,
    longitude: 148.2636783,
    zoom: 9,
    bearing: 0,
    pitch: 0
)

func resolveInitialMapSceneCamera(
    currentMapOpenKey: MapOpenKey?,
    lastViewedCamera: SavedMapCamera?,
    savedCamerasByMapKey: [String: SavedMapCamera]
) -> SavedMapCamera {
    if let currentMapOpenKey,
       let savedCamera = savedCamerasByMapKey[currentMapOpenKey.rawValue] {
        return savedCamera
    }

    return lastViewedCamera ?? defaultMapSceneCamera
}
