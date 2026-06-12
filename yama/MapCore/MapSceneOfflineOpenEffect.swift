import Foundation

let defaultMapStyleURI = "asset://defaultstyle.json"

struct MapSceneOfflineRegionDefinition: Equatable, Sendable {
    let styleURI: String
    let bounds: RegionBounds
    let selectedSourceIDs: [String]
    let maximumZoom: Double
}

struct OfflineRegionOpenEffectState: Equatable, Sendable {
    let mapOpenKey: MapOpenKey
    let metadata: OfflineRegionMetadata
    let activeRegionID: String
    let activeRegionName: String
    let setsMapConnected: Bool
    let styleSelection: ResolvedStyleSelection
    let definition: MapSceneOfflineRegionDefinition?
    let maxZoom: Double
    let cameraAction: MapSceneCameraAction
}

func resolveOfflineStyleSelection(
    styleURI: String?,
    metadataJSON: String?
) -> ResolvedStyleSelection {
    let resolvedStyleURI = styleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? defaultMapStyleURI
    let metadata = parseOfflineRegionMetadata(metadataJSON)
    return ResolvedStyleSelection(
        styleID: metadata.styleID ?? styleIDFromStyleURI(resolvedStyleURI),
        styleURI: resolvedStyleURI
    )
}

func resolveOfflineRegionDisplayLabel(
    metadata: OfflineRegionMetadata,
    offlineRegionID: String
) -> String {
    metadata.sourceRegionName
        ?? metadata.sourceRegionID
        ?? metadata.regionID
        ?? metadata.userLabel
        ?? offlineRegionID
}

func resolveOfflineRegionOpenEffect(
    offlineTarget: SelectedOfflineMapTarget,
    previousMapOpenKey: MapOpenKey?,
    savedCamera: SavedMapCamera?
) -> OfflineRegionOpenEffectState? {
    guard let mapOpenKey = MapOpenKey(target: .offline(offlineTarget)) else {
        return nil
    }

    let metadata = parseOfflineRegionMetadata(offlineTarget.metadataJSON)
    let styleSelection = resolveOfflineStyleSelection(
        styleURI: offlineTarget.styleURI,
        metadataJSON: offlineTarget.metadataJSON
    )
    let definition = resolveOfflineRegionDefinition(
        metadata: metadata,
        styleSelection: styleSelection,
        maxZoom: 25.5
    )
    let cameraAction: MapSceneCameraAction
    if shouldRestoreSavedCamera(
        previousMapOpenKey: previousMapOpenKey,
        nextMapOpenKey: mapOpenKey,
        savedCamera: savedCamera
    ), let savedCamera {
        cameraAction = .restore(savedCamera)
    } else if let bounds = definition?.bounds {
        cameraAction = .fitBounds(bounds)
    } else {
        cameraAction = .none
    }

    return OfflineRegionOpenEffectState(
        mapOpenKey: mapOpenKey,
        metadata: metadata,
        activeRegionID: metadata.regionID ?? offlineTarget.offlineRegionID,
        activeRegionName: resolveOfflineRegionDisplayLabel(
            metadata: metadata,
            offlineRegionID: offlineTarget.offlineRegionID
        ),
        setsMapConnected: false,
        styleSelection: styleSelection,
        definition: definition,
        maxZoom: 25.5,
        cameraAction: cameraAction
    )
}

func resolveOfflineRegionDefinition(
    metadata: OfflineRegionMetadata,
    styleSelection: ResolvedStyleSelection,
    maxZoom: Double
) -> MapSceneOfflineRegionDefinition? {
    guard let bounds = metadata.bounds else {
        return nil
    }

    return MapSceneOfflineRegionDefinition(
        styleURI: styleSelection.styleURI,
        bounds: bounds,
        selectedSourceIDs: metadata.selectedSourceIDs,
        maximumZoom: maxZoom
    )
}

private func styleIDFromStyleURI(_ styleURI: String) -> String? {
    guard let range = styleURI.range(of: "/styles/"),
          let endRange = styleURI.range(of: "/style.json", range: range.upperBound..<styleURI.endIndex),
          range.upperBound < endRange.lowerBound else {
        return nil
    }
    return String(styleURI[range.upperBound..<endRange.lowerBound]).nilIfEmpty
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
