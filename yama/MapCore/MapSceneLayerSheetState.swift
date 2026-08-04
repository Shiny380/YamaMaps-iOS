import Foundation

struct MapSceneLayerSheetState: Equatable, Sendable {
    let isPresented: Bool
    let baseMaps: [MapStyle]
    let selectedBaseMap: MapStyle?
    let baseMapSelectionEnabled: Bool
    let layerGroups: [LayerGroup]
    let allowLayering: Bool
    let expandedGroupIDs: Set<String>
    let entitlements: UserEntitlements

    init(
        input: MapSceneInput,
        selectedOnlineRegion: NavRegion?,
        entitlements: UserEntitlements,
        layerGroups: [LayerGroup] = [],
        allowLayering: Bool = false,
        expandedGroupIDs: Set<String> = []
    ) {
        let resolvedSelectedBaseMap = resolveBaseMapChoice(
            baseMapStyles: input.baseMapStyles,
            styleID: input.activeStyleSelection?.styleID
        )
        let baseMapSelectionEnabled = input.isOnlineTargetSelected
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
            expandedGroupIDs: expandedGroupIDs,
            entitlements: entitlements
        )
    }

    private init(
        isPresented: Bool,
        baseMaps: [MapStyle],
        selectedBaseMap: MapStyle?,
        baseMapSelectionEnabled: Bool,
        layerGroups: [LayerGroup],
        allowLayering: Bool,
        expandedGroupIDs: Set<String>,
        entitlements: UserEntitlements
    ) {
        self.isPresented = isPresented
        self.baseMaps = baseMaps
        self.selectedBaseMap = selectedBaseMap
        self.baseMapSelectionEnabled = baseMapSelectionEnabled
        self.layerGroups = layerGroups
        self.allowLayering = allowLayering
        self.expandedGroupIDs = expandedGroupIDs
        self.entitlements = entitlements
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

    func canAccess(_ group: LayerGroup) -> Bool {
        EntitlementPolicy.canAccess(group.access, entitlements: entitlements)
    }

    func isLocked(_ group: LayerGroup) -> Bool {
        !canAccess(group)
    }

    func togglingExpanded(groupID: String) -> MapSceneLayerSheetState {
        guard let targetGroup = layerGroups.first(where: { $0.id == groupID }),
              canAccess(targetGroup) else {
            return self
        }
        var expandedGroupIDs = expandedGroupIDs
        if expandedGroupIDs.contains(groupID) {
            expandedGroupIDs.remove(groupID)
        } else {
            expandedGroupIDs.insert(groupID)
        }
        return copy(expandedGroupIDs: expandedGroupIDs)
    }

    func updatingVisibility(groupID: String, isVisible: Bool) -> MapSceneLayerSheetState {
        guard let targetGroup = layerGroups.first(where: { $0.id == groupID }),
              canAccess(targetGroup) else {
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
                group.updatingVisibility(isVisible)
            }
            updatedLayerGroups = remapLayerGroups(using: update)
        }

        return copy(layerGroups: updatedLayerGroups)
    }

    func updatingOpacity(groupID: String, opacity: Double) -> MapSceneLayerSheetState {
        guard let targetGroup = layerGroups.first(where: { $0.id == groupID }),
              canAccess(targetGroup) else {
            return self
        }

        let clampedOpacity = min(max(opacity, 0), 1)
        let update = updateLayerGroups(currentGroups: layerGroupsByID, groupID: groupID) { group in
            group.updatingOpacity(clampedOpacity)
        }
        return copy(layerGroups: remapLayerGroups(using: update))
    }

    func updatingAllowLayering(_ allowLayering: Bool) -> MapSceneLayerSheetState {
        if allowLayering {
            return copy(allowLayering: true)
        }

        let normalized = normalizeExclusiveLayerGroups(
            currentGroups: layerGroupsByID,
            orderedGroupIDs: layerGroups.map(\.id)
        )
        return copy(
            layerGroups: remapLayerGroups(using: normalized.groups),
            allowLayering: false
        )
    }

    func mergingPresentationState(from previousState: MapSceneLayerSheetState) -> MapSceneLayerSheetState {
        let validExpandedGroupIDs = previousState.expandedGroupIDs.filter { groupID in
            layerGroups.contains(where: { $0.id == groupID })
        }
        return copy(expandedGroupIDs: validExpandedGroupIDs)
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
            expandedGroupIDs: expandedGroupIDs ?? self.expandedGroupIDs,
            entitlements: entitlements
        )
    }
}
