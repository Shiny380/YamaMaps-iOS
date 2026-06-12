import Testing
@testable import yama

struct OfflineRegionSaveDialogStateTests {
    @Test func defaultsUseVisibleLayerSelectionAndStartZoom() {
        let state = OfflineRegionSaveDialogState(
            selection: OfflineRegionSelection(
                vertices: [
                    OfflineSelectionVertex(latitude: 1, longitude: 0),
                    OfflineSelectionVertex(latitude: 1, longitude: 1),
                    OfflineSelectionVertex(latitude: 2, longitude: 1),
                    OfflineSelectionVertex(latitude: 2, longitude: 0)
                ],
                userLabel: "",
                minZoom: 0,
                maxZoom: 0
            ),
            startZoom: 4,
            tileSources: [
                "roads": TileSource(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                ),
                "imagery": TileSource(
                    id: "imagery",
                    label: "Imagery",
                    layers: [StyleLayer(id: "imagery-layer")]
                )
            ],
            layerGroups: [
                "roads": LayerGroup(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")],
                    visible: true
                ),
                "imagery": LayerGroup(
                    id: "imagery",
                    label: "Imagery",
                    layers: [StyleLayer(id: "imagery-layer")],
                    visible: false
                )
            ]
        )

        #expect(state.userLabel == "")
        #expect(state.minZoom == 4)
        #expect(state.maxZoom == 16)
        #expect(state.selectedSourceIDs == ["roads"])
    }

    @Test func defaultsSeedBlankNameEvenWhenSelectionCarriesPreviousLabel() {
        let state = OfflineRegionSaveDialogState(
            selection: OfflineRegionSelection(
                vertices: [
                    OfflineSelectionVertex(latitude: 1, longitude: 0),
                    OfflineSelectionVertex(latitude: 1, longitude: 1),
                    OfflineSelectionVertex(latitude: 2, longitude: 1),
                    OfflineSelectionVertex(latitude: 2, longitude: 0)
                ],
                userLabel: "Previous Name",
                minZoom: 0,
                maxZoom: 0
            ),
            startZoom: 4,
            tileSources: [:],
            layerGroups: [:]
        )

        #expect(state.userLabel == "")
    }

    @Test func overLimitDisablesConfirmUsingStrictGreaterThanRule() {
        var state = OfflineRegionSaveDialogState(
            selection: OfflineRegionSelection(
                vertices: [
                    OfflineSelectionVertex(latitude: -10, longitude: -10),
                    OfflineSelectionVertex(latitude: -10, longitude: 10),
                    OfflineSelectionVertex(latitude: 10, longitude: 10),
                    OfflineSelectionVertex(latitude: 10, longitude: -10)
                ],
                userLabel: "Test",
                minZoom: 0,
                maxZoom: 0
            ),
            startZoom: 0,
            tileSources: [
                "roads": TileSource(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")])
            ],
            layerGroups: [
                "roads": LayerGroup(id: "roads", label: "Roads", layers: [StyleLayer(id: "roads")], visible: true)
            ],
            maxTileCount: 1
        )

        state.setSourceSelected(sourceID: "roads", isSelected: true)

        #expect(state.tileCountEstimate.isOverLimit)
        #expect(state.confirmEnabled == false)
        #expect(state.overLimitMessage == "Tile count exceeds limit of 1.")
    }

    @Test func saveResultPreservesVisibleSourceOrderAndZooms() {
        var state = OfflineRegionSaveDialogState(
            selection: OfflineRegionSelection(
                vertices: [
                    OfflineSelectionVertex(latitude: 1, longitude: 0),
                    OfflineSelectionVertex(latitude: 1, longitude: 1),
                    OfflineSelectionVertex(latitude: 2, longitude: 1),
                    OfflineSelectionVertex(latitude: 2, longitude: 0)
                ],
                userLabel: "Original",
                minZoom: 0,
                maxZoom: 0
            ),
            startZoom: 2,
            tileSources: [
                "zebra": TileSource(id: "zebra", label: "Zebra", layers: [StyleLayer(id: "zebra")]),
                "alpha": TileSource(id: "alpha", label: "Alpha", layers: [StyleLayer(id: "alpha")])
            ],
            layerGroups: [:]
        )

        state.updateUserLabel("Saved")
        state.updateMinZoom(3)
        state.updateMaxZoom(7)
        state.setSourceSelected(sourceID: "alpha", isSelected: true)
        state.setSourceSelected(sourceID: "zebra", isSelected: true)

        let result = state.saveResult()

        #expect(result.userLabel == "Saved")
        #expect(result.minZoom == 3)
        #expect(result.maxZoom == 7)
        #expect(result.selectedSourceIDs == ["alpha", "zebra"])
    }

    @Test func bundleTileLimitProviderParsesConfiguredValue() {
        let provider = BundleOfflineRegionTileLimitProvider(rawValue: "7000")

        #expect(provider.maxTileCount == 7000)
    }

    @Test func bundleTileLimitProviderFallsBackForInvalidValue() {
        let provider = BundleOfflineRegionTileLimitProvider(rawValue: "not-a-number")

        #expect(provider.maxTileCount == 5000)
    }
}
