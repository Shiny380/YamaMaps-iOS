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

    private func makeState(
        layerGroups: [LayerGroup],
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
            layerGroups: layerGroups,
            allowLayering: false,
            expandedGroupIDs: expandedGroupIDs
        )
    }
}
