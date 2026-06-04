import Foundation

struct MapSceneLayerSheetState: Equatable, Sendable {
    let isPresented: Bool
    let baseMaps: [MapStyle]
    let selectedBaseMap: MapStyle?
    let baseMapSelectionEnabled: Bool
    let layerGroups: [LayerGroup]
    let allowLayering: Bool
    let expandedGroupIDs: Set<String>

    init(
        input: MapSceneInput,
        selectedOnlineRegion: NavRegion?,
        layerGroups: [LayerGroup] = [],
        allowLayering: Bool = false,
        expandedGroupIDs: Set<String> = []
    ) {
        let selectedStyle: ResolvedStyleSelection? = switch input.selectedTarget {
        case .online:
            input.onlineRegionOpenEffect?.styleSelection
        case .offline:
            input.offlineRegionOpenEffect?.styleSelection
        case nil:
            nil
        }

        let resolvedSelectedBaseMap = resolveBaseMapChoice(
            baseMapStyles: input.baseMapStyles,
            styleID: selectedStyle?.styleID
        )
        let baseMapSelectionEnabled = input.selectedTarget?.kind == .online
        let baseMaps: [MapStyle]
        if baseMapSelectionEnabled {
            baseMaps = resolveAvailableBaseMapStyles(
                baseMapStyles: input.baseMapStyles,
                onlineRegion: selectedOnlineRegion
            )
        } else {
            baseMaps = resolvedSelectedBaseMap.map { [$0] } ?? []
        }

        self.init(
            isPresented: input.uiState.activeSheet == .layers,
            baseMaps: baseMaps,
            selectedBaseMap: resolvedSelectedBaseMap,
            baseMapSelectionEnabled: baseMapSelectionEnabled,
            layerGroups: layerGroups,
            allowLayering: allowLayering,
            expandedGroupIDs: expandedGroupIDs
        )
    }

    private init(
        isPresented: Bool,
        baseMaps: [MapStyle],
        selectedBaseMap: MapStyle?,
        baseMapSelectionEnabled: Bool,
        layerGroups: [LayerGroup],
        allowLayering: Bool,
        expandedGroupIDs: Set<String>
    ) {
        self.isPresented = isPresented
        self.baseMaps = baseMaps
        self.selectedBaseMap = selectedBaseMap
        self.baseMapSelectionEnabled = baseMapSelectionEnabled
        self.layerGroups = layerGroups
        self.allowLayering = allowLayering
        self.expandedGroupIDs = expandedGroupIDs
    }

    var normalLayerGroups: [LayerGroup] {
        layerGroups.filter { !$0.avoidOverlap }
    }

    var overlapLayerGroups: [LayerGroup] {
        layerGroups.filter(\.avoidOverlap)
    }

    var hasOverlapLayerGroups: Bool {
        !overlapLayerGroups.isEmpty
    }

    func isExpanded(groupID: String) -> Bool {
        expandedGroupIDs.contains(groupID)
    }

    func togglingExpanded(groupID: String) -> MapSceneLayerSheetState {
        var expandedGroupIDs = expandedGroupIDs
        if expandedGroupIDs.contains(groupID) {
            expandedGroupIDs.remove(groupID)
        } else {
            expandedGroupIDs.insert(groupID)
        }
        return copy(expandedGroupIDs: expandedGroupIDs)
    }

    func updatingVisibility(groupID: String, isVisible: Bool) -> MapSceneLayerSheetState {
        guard let targetGroup = layerGroups.first(where: { $0.id == groupID }) else {
            return self
        }

        let updatedLayerGroups: [LayerGroup]
        if targetGroup.avoidOverlap && !allowLayering && isVisible {
            let update = selectExclusiveLayerGroup(
                currentGroups: layerGroupsByID,
                selectedGroupID: groupID
            )
            updatedLayerGroups = remapLayerGroups(using: update.groups)
        } else {
            let update = updateLayerGroups(currentGroups: layerGroupsByID, groupID: groupID) { group in
                LayerGroup(
                    id: group.id,
                    label: group.label,
                    isRaster: group.isRaster,
                    layers: group.layers,
                    visible: isVisible,
                    opacity: group.opacity,
                    avoidOverlap: group.avoidOverlap
                )
            }
            updatedLayerGroups = remapLayerGroups(using: update)
        }

        return copy(layerGroups: updatedLayerGroups)
    }

    func updatingOpacity(groupID: String, opacity: Double) -> MapSceneLayerSheetState {
        let clampedOpacity = min(max(opacity, 0), 1)
        let update = updateLayerGroups(currentGroups: layerGroupsByID, groupID: groupID) { group in
            LayerGroup(
                id: group.id,
                label: group.label,
                isRaster: group.isRaster,
                layers: group.layers,
                visible: group.visible,
                opacity: clampedOpacity,
                avoidOverlap: group.avoidOverlap
            )
        }
        return copy(layerGroups: remapLayerGroups(using: update))
    }

    func updatingAllowLayering(_ allowLayering: Bool) -> MapSceneLayerSheetState {
        if allowLayering {
            return copy(allowLayering: true)
        }

        let normalized = normalizeExclusiveLayerGroups(currentGroups: layerGroupsByID)
        return copy(
            layerGroups: remapLayerGroups(using: normalized.groups),
            allowLayering: false
        )
    }

    private var layerGroupsByID: [String: LayerGroup] {
        Dictionary(uniqueKeysWithValues: layerGroups.map { ($0.id, $0) })
    }

    private func remapLayerGroups(using updatedByID: [String: LayerGroup]) -> [LayerGroup] {
        layerGroups.map { updatedByID[$0.id] ?? $0 }
    }

    private func copy(
        layerGroups: [LayerGroup]? = nil,
        allowLayering: Bool? = nil,
        expandedGroupIDs: Set<String>? = nil
    ) -> MapSceneLayerSheetState {
        MapSceneLayerSheetState(
            isPresented: isPresented,
            baseMaps: baseMaps,
            selectedBaseMap: selectedBaseMap,
            baseMapSelectionEnabled: baseMapSelectionEnabled,
            layerGroups: layerGroups ?? self.layerGroups,
            allowLayering: allowLayering ?? self.allowLayering,
            expandedGroupIDs: expandedGroupIDs ?? self.expandedGroupIDs
        )
    }
}
