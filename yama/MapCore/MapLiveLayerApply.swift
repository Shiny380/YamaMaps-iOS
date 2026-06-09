import Foundation
#if canImport(MapLibre)
import MapLibre
#endif

/// Result of applying exclusive layer-group visibility changes.
struct LayerGroupVisibilityUpdate: Equatable, Sendable {
    let groups: [String: LayerGroup]
    let changedGroupIDs: Set<String>
}

// MARK: - Live map apply

#if canImport(MapLibre)
/// Applies layer-group visibility and opacity to every concrete
/// `MLNStyleLayer` in the map view's current style.
///
/// This is the iOS equivalent of Android's `applyLayerSettings`.
func applyLayerSettings(
    layerGroups: [String: LayerGroup],
    mapView: MLNMapView
) {
    guard let style = mapView.style else { return }

    for (_, layerGroup) in layerGroups {
        for layer in layerGroup.layers {
            guard let styleLayer = style.layer(withIdentifier: layer.id) else {
                continue
            }

            styleLayer.isVisible = layerGroup.visible

            if let rasterLayer = styleLayer as? MLNRasterStyleLayer {
                rasterLayer.rasterOpacity = NSExpression(
                    forConstantValue: layerGroup.opacity
                )
            }
        }
    }
}
#endif

// MARK: - Exclusive layer-group helpers

/// Radio-style selection for overlap groups:
/// selects `selectedGroupID`, hides every other `avoidOverlap` group.
func selectExclusiveLayerGroup(
    currentGroups: [String: LayerGroup],
    selectedGroupID: String
) -> LayerGroupVisibilityUpdate {
    var changedGroupIDs = Set<String>()

    let updatedGroups = currentGroups.mapValues { group in
        guard group.avoidOverlap else { return group }

        let shouldBeVisible = group.id == selectedGroupID
        if group.visible == shouldBeVisible {
            return group
        }

        changedGroupIDs.insert(group.id)
        return group.updatingVisibility(shouldBeVisible)
    }

    return LayerGroupVisibilityUpdate(
        groups: updatedGroups,
        changedGroupIDs: changedGroupIDs
    )
}

/// When turning layering off, ensure only the first visible
/// `avoidOverlap` group stays visible; hide the rest.
func normalizeExclusiveLayerGroups(
    currentGroups: [String: LayerGroup]
) -> LayerGroupVisibilityUpdate {
    let firstVisibleGroupID = currentGroups.values
        .filter { $0.avoidOverlap && $0.visible }
        .sorted {
            if $0.label != $1.label {
                return $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending
            }
            return $0.id.localizedCaseInsensitiveCompare($1.id) == .orderedAscending
        }
        .first?
        .id

    guard let firstVisibleGroupID else {
        return LayerGroupVisibilityUpdate(
            groups: currentGroups,
            changedGroupIDs: []
        )
    }

    return selectExclusiveLayerGroup(
        currentGroups: currentGroups,
        selectedGroupID: firstVisibleGroupID
    )
}

/// Applies `transform` to the layer group identified by `groupID`
/// inside `currentGroups`. Returns a new dictionary.
func updateLayerGroups(
    currentGroups: [String: LayerGroup],
    groupID: String,
    transform: (LayerGroup) -> LayerGroup
) -> [String: LayerGroup] {
    guard let currentGroup = currentGroups[groupID] else {
        return currentGroups
    }

    let updatedGroup = transform(currentGroup)
    var mutable = currentGroups
    mutable[groupID] = updatedGroup
    return mutable
}
