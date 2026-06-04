import Testing
@testable import yama

@MainActor
struct MapSceneRuntimeChildrenTests {
    private let tileSources = [
        "imagery": TileSource(
            id: "imagery",
            label: "Imagery",
            isRaster: true,
            layers: [StyleLayer(id: "imagery-layer")],
            legend: .colorScale(ColorScaleLegend(title: "Snow", unit: nil, items: [LegendItem(label: "L", color: "#FFFFFF")])),
            provider: "mapbox"
        )
    ]
    private let layerGroups = [
        "imagery": LayerGroup(
            id: "imagery",
            label: "Imagery",
            isRaster: true,
            layers: [StyleLayer(id: "imagery-layer")],
            visible: true
        )
    ]
    @Test func drawModeShowsDrawingChildrenAndLegends() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            tileSources: tileSources,
            layerGroups: layerGroups,
            uiState: MapSceneUIState(activityState: .draw)
        )

        let children = resolveMapSceneRuntimeChildren(input: input)

        #expect(children.map(\.kind) == [
            .drawingOverlay,
            .drawingGestureOverlay,
            .visibleLegends,
            .mapboxLogo
        ])
    }

    @Test func createRegionModeShowsDownloadChildrenOnlyForOnlineTarget() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            tileSources: tileSources,
            layerGroups: layerGroups,
            uiState: MapSceneUIState(activityState: .createRegion)
        )

        let children = resolveMapSceneRuntimeChildren(input: input)

        #expect(children.map(\.kind) == [
            .drawingOverlay,
            .downloadSelector,
            .downloadGestureOverlay,
            .visibleLegends,
            .mapboxLogo
        ])
    }

    @Test func recordModeShowsRecordingAndDisplayedRouteWhenVisible() throws {
        let target = try #require(SelectedOfflineMapTarget(offlineRegionID: "pack-1"))
        let route = RouteDisplayPayload(recordingID: "rec-1", regionID: "region-1", name: "Track", pointCount: 10)
        let input = MapSceneInput(
            selectedTarget: .offline(target),
            regionNavigationNonce: 2,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(displayedRoute: route),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 8, bearing: 0, pitch: 0),
            tileSources: tileSources,
            layerGroups: layerGroups,
            uiState: MapSceneUIState(activityState: .record, isDisplayedRouteVisible: true)
        )

        let children = resolveMapSceneRuntimeChildren(input: input)

        #expect(children.map(\.kind) == [
            .drawingOverlay,
            .displayedRouteOverlay,
            .activeRecordingOverlay,
            .visibleLegends,
            .mapboxLogo
        ])
    }

    @Test func hiddenOverlaysStayOutOfRuntimeChildren() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let route = RouteDisplayPayload(recordingID: "rec-2", regionID: "region-1", name: "Hidden Track", pointCount: 3)
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 3,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(displayedRoute: route),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -34, longitude: 150, zoom: 6, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(
                activityState: .default,
                isDrawingCanvasVisible: false,
                isDisplayedRouteVisible: false
            )
        )

        let children = resolveMapSceneRuntimeChildren(input: input)

        #expect(children.map(\.kind).isEmpty)
    }
}
