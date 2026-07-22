import Testing
@testable import yama

@MainActor
struct MapSceneLayerSheetStateTests {
    @Test func onlineSheetUsesRegionFilteredBaseMapsAndEnablesSelection() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 0,
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "satellite", label: "Satellite"),
                MapStyle(id: "topo", label: "Topo")
            ],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: OnlineRegionOpenEffectState(
                mapOpenKey: try #require(MapOpenKey(onlineRegionID: "region-1")),
                activeRegionID: "region-1",
                activeRegionName: "Region One",
                bounds: nil,
                setsMapConnected: true,
                styleSelection: ResolvedStyleSelection(styleID: "satellite", styleURI: "https://example.com/styles/satellite/style.json"),
                cameraAction: .none
            ),
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 9,
                bearing: 0,
                pitch: 0
            ),
            uiState: MapSceneUIState(activeSheet: .layers)
        )
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: nil,
            available: true,
            subRegions: [],
            availableStyleIDs: ["satellite", "terrain"],
            defaultStyleID: "satellite",
            info: nil
        )

        let state = MapSceneLayerSheetState(
            input: input,
            selectedOnlineRegion: region,
            layerGroups: [],
            allowLayering: false
        )

        #expect(state.isPresented)
        #expect(state.baseMapSelectionEnabled)
        #expect(state.baseMaps == [
            MapStyle(id: "satellite", label: "Satellite"),
            MapStyle(id: "terrain", label: "Terrain")
        ])
        #expect(state.selectedBaseMap == MapStyle(id: "satellite", label: "Satellite"))
    }

    @Test func togglingExpandedAddsAndRemovesGroupID() {
        let state = MapSceneLayerSheetState(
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
                uiState: MapSceneUIState(activeSheet: .layers)
            ),
            selectedOnlineRegion: nil,
            layerGroups: [
                LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads-line")])
            ]
        )

        let expanded = state.togglingExpanded(groupID: "roads")
        let collapsed = expanded.togglingExpanded(groupID: "roads")

        #expect(expanded.isExpanded(groupID: "roads"))
        #expect(collapsed.isExpanded(groupID: "roads") == false)
    }

    @Test func exclusiveOverlapVisibilityHidesOtherOverlapGroupsWhenLayeringDisabled() {
        let state = MapSceneLayerSheetState(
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
                uiState: MapSceneUIState(activeSheet: .layers)
            ),
            selectedOnlineRegion: nil,
            layerGroups: [
                LayerGroup(id: "a", label: "A", layers: [StyleLayer(id: "a")], visible: true, avoidOverlap: true),
                LayerGroup(id: "b", label: "B", layers: [StyleLayer(id: "b")], visible: false, avoidOverlap: true)
            ],
            allowLayering: false
        )

        let updated = state.updatingVisibility(groupID: "b", isVisible: true)

        #expect(updated.layerGroups[0].visible == false)
        #expect(updated.layerGroups[1].visible == true)
    }

    @Test func opacityUpdatesClampToZeroThroughOne() {
        let state = MapSceneLayerSheetState(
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
                uiState: MapSceneUIState(activeSheet: .layers)
            ),
            selectedOnlineRegion: nil,
            layerGroups: [
                LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads-line")], opacity: 0.6)
            ]
        )

        let high = state.updatingOpacity(groupID: "roads", opacity: 4)
        let low = state.updatingOpacity(groupID: "roads", opacity: -1)

        #expect(high.layerGroups[0].opacity == 1)
        #expect(low.layerGroups[0].opacity == 0)
    }

    @Test func turningLayeringOffNormalizesVisibleOverlapGroups() {
        let state = MapSceneLayerSheetState(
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
                uiState: MapSceneUIState(activeSheet: .layers)
            ),
            selectedOnlineRegion: nil,
            layerGroups: [
                LayerGroup(id: "a", label: "A", layers: [StyleLayer(id: "a")], visible: true, avoidOverlap: true),
                LayerGroup(id: "b", label: "B", layers: [StyleLayer(id: "b")], visible: true, avoidOverlap: true)
            ],
            allowLayering: true
        )

        let updated = state.updatingAllowLayering(false)

        #expect(updated.allowLayering == false)
        #expect(updated.layerGroups.filter(\.visible).count == 1)
    }

    @Test func turningLayeringOffKeepsFirstVisibleOverlapGroupInCurrentOrder() {
        let state = MapSceneLayerSheetState(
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
                uiState: MapSceneUIState(activeSheet: .layers)
            ),
            selectedOnlineRegion: nil,
            layerGroups: [
                LayerGroup(id: "slope-angle", label: "Slope Angle", layers: [StyleLayer(id: "slope")], visible: true, avoidOverlap: true),
                LayerGroup(id: "aspect", label: "Aspect", layers: [StyleLayer(id: "aspect")], visible: true, avoidOverlap: true)
            ],
            allowLayering: true
        )

        let updated = state.updatingAllowLayering(false)

        #expect(updated.layerGroups[0].id == "slope-angle")
        #expect(updated.layerGroups[0].visible == true)
        #expect(updated.layerGroups[1].id == "aspect")
        #expect(updated.layerGroups[1].visible == false)
    }

    @Test func inputOrderedLayerGroupsPreservesSourceOrderAcrossPartitions() {
        let input = MapSceneInput(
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
            layerGroups: [
                "aspect": LayerGroup(id: "aspect", label: "Aspect", layers: [StyleLayer(id: "aspect")], avoidOverlap: true),
                "roads": LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")]),
                "slope-angle": LayerGroup(id: "slope-angle", label: "Slope Angle", layers: [StyleLayer(id: "slope")], avoidOverlap: true),
                "trails": LayerGroup(id: "trails", label: "Trails", layers: [StyleLayer(id: "trails")])
            ],
            layerGroupOrder: ["aspect", "roads", "slope-angle", "trails"],
            uiState: MapSceneUIState(activeSheet: .layers)
        )

        let state = MapSceneLayerSheetState(
            input: input,
            selectedOnlineRegion: nil,
            layerGroups: input.orderedLayerGroups,
            allowLayering: false
        )

        #expect(state.normalLayerGroups.map(\.id) == ["roads", "trails"])
        #expect(state.overlapLayerGroups.map(\.id) == ["aspect", "slope-angle"])
    }

    @Test func offlineSheetShowsOnlyCurrentStyleAndDisablesSelection() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-1",
                sourceRegionID: "region-1",
                metadataJSON: "{\"style_id\":\"terrain\"}",
                styleURI: "https://example.com/tiles/styles/terrain/style.json"
            )
        )
        let input = MapSceneInput(
            selectedTarget: .offline(target),
            regionNavigationNonce: 0,
            baseMapStyles: [
                MapStyle(id: "terrain", label: "Terrain"),
                MapStyle(id: "satellite", label: "Satellite")
            ],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: OfflineRegionOpenEffectState(
                mapOpenKey: try #require(MapOpenKey(target: .offline(target))),
                metadata: parseOfflineRegionMetadata(target.metadataJSON),
                activeRegionID: "region-1",
                activeRegionName: "Region One",
                setsMapConnected: false,
                styleSelection: ResolvedStyleSelection(styleID: "terrain", styleURI: "https://example.com/tiles/styles/terrain/style.json"),
                definition: nil,
                maxZoom: 25.5,
                cameraAction: .none
            ),
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 9,
                bearing: 0,
                pitch: 0
            ),
            uiState: MapSceneUIState(activeSheet: .layers)
        )

        let state = MapSceneLayerSheetState(
            input: input,
            selectedOnlineRegion: nil,
            layerGroups: [],
            allowLayering: false
        )

        #expect(state.baseMapSelectionEnabled == false)
        #expect(state.baseMaps == [MapStyle(id: "terrain", label: "Terrain")])
        #expect(state.selectedBaseMap == MapStyle(id: "terrain", label: "Terrain"))
    }
}
