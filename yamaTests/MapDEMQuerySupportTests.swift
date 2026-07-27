import Testing
@testable import yama

struct MapDEMQuerySupportTests {
    @Test func preferredRasterDEMSourceUsesOfflineSelectionFirst() {
        let selected = resolvePreferredRasterDEMSourceID(
            tileSources: [
                "dem-a": rasterDEMSource(id: "dem-a", label: "Alpha", layers: ["hillshade-a"]),
                "dem-b": rasterDEMSource(id: "dem-b", label: "Beta", layers: ["hillshade-b"])
            ],
            layerGroups: [
                "terrain": layerGroup(id: "terrain", layers: ["hillshade-a"], visible: true)
            ],
            preferredSourceIDs: ["dem-b"]
        )

        #expect(selected == "dem-b")
    }

    @Test func preferredRasterDEMSourceUsesVisibleLayerWhenNoOfflineSelection() {
        let selected = resolvePreferredRasterDEMSourceID(
            tileSources: [
                "dem-a": rasterDEMSource(id: "dem-a", label: "Alpha", layers: ["hillshade-a"]),
                "dem-b": rasterDEMSource(id: "dem-b", label: "Beta", layers: ["hillshade-b"])
            ],
            layerGroups: [
                "terrain": layerGroup(id: "terrain", layers: ["hillshade-b"], visible: true)
            ]
        )

        #expect(selected == "dem-b")
    }

    @Test func preferredRasterDEMSourceFallsBackToStableLabelOrdering() {
        let selected = resolvePreferredRasterDEMSourceID(
            tileSources: [
                "dem-z": rasterDEMSource(id: "dem-z", label: "Zulu"),
                "dem-a": rasterDEMSource(id: "dem-a", label: "Alpha")
            ],
            layerGroups: [:]
        )

        #expect(selected == "dem-a")
    }

    @Test func normalizeMapDEMStyleURLStringTrimsBlankValues() {
        #expect(normalizeMapDEMStyleURLString("  asset://style.json  ") == "asset://style.json")
        #expect(normalizeMapDEMStyleURLString("   ") == nil)
        #expect(normalizeMapDEMStyleURLString(nil) == nil)
    }
}

private func rasterDEMSource(id: String, label: String, layers: [String] = []) -> TileSource {
    TileSource(
        id: id,
        label: label,
        type: "raster-dem",
        layers: layers.map(StyleLayer.init(id:))
    )
}

private func layerGroup(id: String, layers: [String], visible: Bool) -> LayerGroup {
    LayerGroup(
        id: id,
        label: id,
        layers: layers.map(StyleLayer.init(id:)),
        visible: visible
    )
}
