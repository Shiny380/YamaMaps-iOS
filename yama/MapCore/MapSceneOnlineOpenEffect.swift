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
    let bounds: RegionBounds?
    let setsMapConnected: Bool
    let styleSelection: ResolvedStyleSelection?
    let cameraAction: MapSceneCameraAction

    init(
        mapOpenKey: MapOpenKey,
        activeRegionID: String,
        activeRegionName: String,
        bounds: RegionBounds? = nil,
        setsMapConnected: Bool,
        styleSelection: ResolvedStyleSelection?,
        cameraAction: MapSceneCameraAction
    ) {
        self.mapOpenKey = mapOpenKey
        self.activeRegionID = activeRegionID
        self.activeRegionName = activeRegionName
        self.bounds = bounds
        self.setsMapConnected = setsMapConnected
        self.styleSelection = styleSelection
        self.cameraAction = cameraAction
    }
}

func resolveOnlineRegionOpenEffect(
    onlineRegion: NavRegion?,
    baseMapStyles: [MapStyle],
    preferredStyleID: String? = nil,
    previousMapOpenKey: MapOpenKey?,
    savedCamera: SavedMapCamera?,
    endpoints: ServerEndpointBuilder = ServerEndpointBuilder()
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
        bounds: onlineRegion.bounds,
        setsMapConnected: true,
        styleSelection: resolveOnlineStyleSelection(
            baseMapStyles: baseMapStyles,
            onlineRegion: onlineRegion,
            preferredStyleID: preferredStyleID,
            endpoints: endpoints
        ),
        cameraAction: cameraAction
    )
}
