import Testing
@testable import yama

@MainActor
struct MapSceneInputTests {
    @Test func copyPreservesLayerOrderingWhenUpdatingViewState() {
        let orderedLayerGroups = [
            LayerGroup(id: "skiing", label: "Skiing", layers: [StyleLayer(id: "skiing")]),
            LayerGroup(id: "hillshade", label: "Hillshade", layers: [StyleLayer(id: "hillshade")], avoidOverlap: true),
            LayerGroup(id: "satellite", label: "Satellite", layers: [StyleLayer(id: "satellite")], avoidOverlap: true)
        ]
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
            layerGroups: Dictionary(uniqueKeysWithValues: orderedLayerGroups.map { ($0.id, $0) }),
            layerGroupOrder: orderedLayerGroups.map(\.id),
            orderedLayerGroups: orderedLayerGroups,
            uiState: MapSceneUIState(activeSheet: .layers)
        )

        let copied = input.copy(
            initialCamera: SavedMapCamera(latitude: 1, longitude: 2, zoom: 3, bearing: 4, pitch: 5),
            currentCanvasName: .some("Canvas"),
            lineTrackingDisplay: .some("12 m"),
            isLineTrackingActive: true,
            isRecordingStarted: true,
            isFreehandActive: true
        )

        #expect(copied.orderedLayerGroups.map(\.id) == ["skiing", "hillshade", "satellite"])
        #expect(copied.layerGroups.keys.sorted() == ["hillshade", "satellite", "skiing"])
    }

    @Test func copyAllowsExplicitNilForOptionalViewState() {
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
            currentCanvasName: "Canvas",
            lineTrackingDisplay: "12 m"
        )

        let copied = input.copy(
            currentCanvasName: .some(nil),
            lineTrackingDisplay: .some(nil)
        )

        #expect(copied.currentCanvasName == nil)
        #expect(copied.lineTrackingDisplay == nil)
    }
}
