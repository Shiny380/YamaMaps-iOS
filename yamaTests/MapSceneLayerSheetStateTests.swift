import Testing
@testable import yama

@MainActor
struct MapSceneLayerSheetStateTests {
    @Test func mergingPresentationStatePreservesExpandedGroupsAcrossParentUpdates() {
        let original = makeState(
            layerGroups: [
                LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")], opacity: 0.6),
                LayerGroup(id: "terrain", label: "Terrain", layers: [StyleLayer(id: "terrain")], opacity: 0.4)
            ],
            expandedGroupIDs: ["terrain"]
        )

        let updated = makeState(
            layerGroups: [
                LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")], opacity: 0.6),
                LayerGroup(id: "terrain", label: "Terrain", layers: [StyleLayer(id: "terrain")], opacity: 0.7)
            ]
        )

        let merged = updated.mergingPresentationState(from: original)

        #expect(merged.expandedGroupIDs == ["terrain"])
        #expect(merged.layerGroups.first(where: { $0.id == "terrain" })?.opacity == 0.7)
    }

    @Test func mergingPresentationStatePrunesExpandedGroupsMissingFromNewState() {
        let original = makeState(
            layerGroups: [
                LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")]),
                LayerGroup(id: "terrain", label: "Terrain", layers: [StyleLayer(id: "terrain")])
            ],
            expandedGroupIDs: ["roads", "terrain"]
        )

        let updated = makeState(
            layerGroups: [
                LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")])
            ]
        )

        let merged = updated.mergingPresentationState(from: original)

        #expect(merged.expandedGroupIDs == ["roads"])
    }

    @Test func layerGroupPartitionsPreserveInputOrder() {
        let state = makeState(layerGroups: [
            LayerGroup(id: "aspect", label: "Aspect", layers: [], avoidOverlap: true),
            LayerGroup(id: "contour", label: "Contour", layers: []),
            LayerGroup(id: "hiking", label: "Hiking", layers: []),
            LayerGroup(id: "hillshade", label: "Hillshade", layers: [], avoidOverlap: true),
            LayerGroup(id: "skiing", label: "Skiing", layers: []),
            LayerGroup(id: "slope-angle", label: "Slope Angle", layers: [], avoidOverlap: true)
        ])

        #expect(state.normalLayerGroups.map(\.id) == ["contour", "hiking", "skiing"])
        #expect(state.overlapLayerGroups.map(\.id) == ["aspect", "hillshade", "slope-angle"])
    }

    @Test func lockedProGroupCannotExpandOrMutate() {
        let lockedGroup = LayerGroup(
            id: "satellite",
            label: "Satellite",
            access: .pro,
            layers: [],
            visible: false,
            opacity: 0.6
        )
        let state = makeState(layerGroups: [lockedGroup], entitlements: .free)

        let expanded = state.togglingExpanded(groupID: "satellite")
        let visibilityUpdated = state.updatingVisibility(groupID: "satellite", isVisible: true)
        let opacityUpdated = state.updatingOpacity(groupID: "satellite", opacity: 0.2)

        #expect(state.canAccess(lockedGroup) == false)
        #expect(state.isLocked(lockedGroup) == true)
        #expect(expanded == state)
        #expect(visibilityUpdated == state)
        #expect(opacityUpdated == state)
    }

    private func makeState(
        layerGroups: [LayerGroup],
        entitlements: UserEntitlements? = nil,
        expandedGroupIDs: Set<String> = []
    ) -> MapSceneLayerSheetState {
        MapSceneLayerSheetState(
            input: MapSceneInput(
                selectedTarget: nil,
                regionNavigationNonce: 0,
                baseMapStyles: [],
                hasServerConnectionIssue: false,
                onlineRegionOpenEffect: nil,
                offlineRegionOpenEffect: nil,
                routeDisplay: MapRouteDisplayState(),
                pendingLibraryOpenRequest: nil,
                pendingExternalOpenRequest: nil,
                resolvedOpenAction: nil,
                initialCamera: SavedMapCamera(latitude: 0, longitude: 0, zoom: 0, bearing: 0, pitch: 0),
                layerGroups: Dictionary(uniqueKeysWithValues: layerGroups.map { ($0.id, $0) }),
                layerGroupOrder: layerGroups.map(\.id),
                orderedLayerGroups: layerGroups,
                uiState: MapSceneUIState(activeSheet: .layers)
            ),
            selectedOnlineRegion: nil,
            entitlements: entitlements ?? .free,
            layerGroups: layerGroups,
            allowLayering: false,
            expandedGroupIDs: expandedGroupIDs
        )
    }
}
