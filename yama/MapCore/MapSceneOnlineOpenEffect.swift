import Foundation

enum MapSceneCameraAction: Equatable, Sendable {
    case none
    case restore(SavedMapCamera)
    case fitBounds(RegionBounds)
}

struct OnlineRegionOpenEffectState: Equatable, Sendable {
    let mapOpenKey: MapOpenKey
    let activeRegionID: String
    let activeRegionName: String
    let setsMapConnected: Bool
    let styleSelection: ResolvedStyleSelection?
    let cameraAction: MapSceneCameraAction
}

func resolveOnlineRegionOpenEffect(
    onlineRegion: NavRegion?,
    baseMapStyles: [MapStyle],
    preferredStyleID: String? = nil,
    previousMapOpenKey: MapOpenKey?,
    savedCamera: SavedMapCamera?
) -> OnlineRegionOpenEffectState? {
    guard let onlineRegion,
          let nextMapOpenKey = MapOpenKey(onlineRegionID: onlineRegion.id) else {
        return nil
    }

    let cameraAction: MapSceneCameraAction
    if shouldRestoreSavedCamera(
        previousMapOpenKey: previousMapOpenKey,
        nextMapOpenKey: nextMapOpenKey,
        savedCamera: savedCamera
    ), let savedCamera {
        cameraAction = .restore(savedCamera)
    } else if let bounds = onlineRegion.bounds {
        cameraAction = .fitBounds(bounds)
    } else {
        cameraAction = .none
    }

    return OnlineRegionOpenEffectState(
        mapOpenKey: nextMapOpenKey,
        activeRegionID: onlineRegion.id,
        activeRegionName: onlineRegion.name,
        setsMapConnected: true,
        styleSelection: resolveOnlineStyleSelection(
            baseMapStyles: baseMapStyles,
            onlineRegion: onlineRegion,
            preferredStyleID: preferredStyleID
        ),
        cameraAction: cameraAction
    )
}
