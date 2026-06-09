import Testing
@testable import yama

@MainActor
struct MapSceneOverlayStackTests {
    @Test func defaultStackKeepsCoreOverlayOrder() {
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
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)
        )
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: nil)

        let stack = resolveMapSceneOverlayStack(
            input: input,
            containerState: containerState
        )

        #expect(stack.map(\.label) == [
            "Base map",
            "Center crosshair",
            "Empty state"
        ])
    }

    @Test func visibleLegendAndMapboxLogoInsertBeforeCoreChrome() throws {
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
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            tileSources: [
                "imagery": TileSource(
                    id: "imagery",
                    label: "Imagery",
                    isRaster: true,
                    layers: [StyleLayer(id: "imagery-layer")],
                    legend: .colorScale(ColorScaleLegend(title: "Snow", unit: nil, items: [LegendItem(label: "L", color: "#FFFFFF")])),
                    provider: "mapbox"
                )
            ],
            layerGroups: [
                "imagery": LayerGroup(id: "imagery", label: "Imagery", isRaster: true, layers: [StyleLayer(id: "imagery-layer")], visible: true)
            ]
        )
        let containerState = MapSceneContainerState(
            input: input,
            selectedOnlineRegionName: "Region One"
        )

        let stack = resolveMapSceneOverlayStack(
            input: input,
            containerState: containerState
        )

        #expect(stack.map(\.label) == [
            "Base map",
            "Legends",
            "Mapbox logo",
            "Center crosshair",
            "Action area",
            "Bearing box"
        ])
    }

    @Test func inMapOverlaysBannerAndLayersSheetFollowDocumentedOrder() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let route = RouteDisplayPayload(
            recordingID: "rec-1",
            regionID: "region-1",
            name: "Morning Route",
            pointCount: 12
        )
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: true,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(displayedRoute: route),
            pendingLibraryOpenRequest: .canvas(
                LibraryCanvasOpenPayload(
                    requestToken: 3,
                    regionID: "region-1",
                    canvasID: "canvas-1",
                    canvasName: "Canvas One"
                )
            ),
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(activeSheet: .layers)
        )
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: "Region One")

        let stack = resolveMapSceneOverlayStack(
            input: input,
            containerState: containerState
        )

        #expect(stack.map(\.label) == [
            "Base map",
            "In-map overlays",
            "Center crosshair",
            "Action area",
            "Bearing box",
            "Connection banner",
            "Layers sheet",
            "Open handoff"
        ])
    }

    @Test func recordingAndFreehandChipsAppearInDocumentedTopChromeOrder() throws {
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
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            isRecordingStarted: true,
            isFreehandActive: true
        )
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: "Region One")

        let stack = resolveMapSceneOverlayStack(
            input: input,
            containerState: containerState
        )

        #expect(stack.map(\.label) == [
            "Base map",
            "Center crosshair",
            "Action area",
            "Bearing box",
            "Recording chip",
            "Freehand chip"
        ])
    }
}
