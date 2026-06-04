import Testing
@testable import yama

@MainActor
struct MapSceneOfflineOpenEffectTests {
    @Test func parsesOfflineMetadataAndResolvesStyleSelection() throws {
        let metadataJSON = """
        {
          "region_id": "region-1",
          "source_region_id": "source-1",
          "source_region_name": "Source One",
          "user_label": "Saved Pack",
          "style_id": "terrain",
          "selected_source_ids": ["roads", "poi"],
          "bounds": { "latN": 1.0, "lonE": 2.0, "latS": 0.0, "lonW": -1.0 }
        }
        """

        let metadata = parseOfflineRegionMetadata(metadataJSON)
        let styleSelection = resolveOfflineStyleSelection(
            styleURI: "https://example.com/tiles/styles/satellite/style.json",
            metadataJSON: metadataJSON
        )

        #expect(metadata.regionID == "region-1")
        #expect(metadata.sourceRegionID == "source-1")
        #expect(metadata.sourceRegionName == "Source One")
        #expect(metadata.userLabel == "Saved Pack")
        #expect(metadata.styleID == "terrain")
        #expect(metadata.selectedSourceIDs == ["roads", "poi"])
        #expect(metadata.bounds == RegionBounds(north: 1.0, east: 2.0, south: 0.0, west: -1.0))
        #expect(styleSelection.styleID == "terrain")
        #expect(styleSelection.styleURI == "https://example.com/tiles/styles/satellite/style.json")
    }

    @Test func sameOfflinePackRestoresSavedCamera() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-42",
                sourceRegionID: "region-1",
                metadataJSON: "{\"region_id\":\"region-1\",\"source_region_name\":\"Alpine\",\"bounds\":{\"latN\":2.0,\"lonE\":3.0,\"latS\":1.0,\"lonW\":0.0}}",
                styleURI: "https://example.com/tiles/styles/terrain/style.json"
            )
        )
        let mapOpenKey = try #require(MapOpenKey(target: .offline(target)))
        let savedCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 10,
            pitch: 20
        )

        let effect = try #require(
            resolveOfflineRegionOpenEffect(
                offlineTarget: target,
                previousMapOpenKey: mapOpenKey,
                savedCamera: savedCamera
            )
        )

        #expect(effect.mapOpenKey == mapOpenKey)
        #expect(effect.activeRegionID == "region-1")
        #expect(effect.activeRegionName == "Alpine")
        #expect(effect.setsMapConnected == false)
        #expect(effect.styleSelection.styleID == "terrain")
        #expect(effect.definition == MapSceneOfflineRegionDefinition(
            styleURI: "https://example.com/tiles/styles/terrain/style.json",
            bounds: RegionBounds(north: 2.0, east: 3.0, south: 1.0, west: 0.0),
            selectedSourceIDs: [],
            maximumZoom: 25.5
        ))
        #expect(effect.maxZoom == 25.5)
        #expect(effect.cameraAction == .restore(savedCamera))
    }

    @Test func missingMetadataFallsBackToDefaultStyleAndNoCameraAction() throws {
        let target = try #require(SelectedOfflineMapTarget(offlineRegionID: "pack-42"))

        let effect = try #require(
            resolveOfflineRegionOpenEffect(
                offlineTarget: target,
                previousMapOpenKey: nil,
                savedCamera: nil
            )
        )

        #expect(effect.activeRegionID == "pack-42")
        #expect(effect.activeRegionName == "pack-42")
        #expect(effect.styleSelection.styleID == nil)
        #expect(effect.styleSelection.styleURI == defaultMapStyleURI)
        #expect(effect.definition == nil)
        #expect(effect.cameraAction == .none)
    }

    @Test func offlineStyleSelectionFallsBackToStyleIDParsedFromStyleURL() {
        let styleSelection = resolveOfflineStyleSelection(
            styleURI: "https://example.com/tiles/styles/topo/style.json",
            metadataJSON: nil
        )

        #expect(styleSelection.styleID == "topo")
        #expect(styleSelection.styleURI == "https://example.com/tiles/styles/topo/style.json")
    }

    @Test func offlineStyleSelectionUsesMetadataStyleIDOverParsedURLStyleID() {
        let styleSelection = resolveOfflineStyleSelection(
            styleURI: "https://example.com/tiles/styles/topo/style.json",
            metadataJSON: #"{"style_id":"terrain"}"#
        )

        #expect(styleSelection.styleID == "terrain")
        #expect(styleSelection.styleURI == "https://example.com/tiles/styles/topo/style.json")
    }

    @Test func offlineBoundsProduceDefinitionAndFitBoundsCameraAction() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-77",
                metadataJSON: "{\"bounds\":{\"latN\":5.0,\"lonE\":6.0,\"latS\":4.0,\"lonW\":3.0},\"selected_source_ids\":[\"contours\"]}",
                styleURI: "https://example.com/tiles/styles/offline/style.json"
            )
        )

        let effect = try #require(
            resolveOfflineRegionOpenEffect(
                offlineTarget: target,
                previousMapOpenKey: nil,
                savedCamera: nil
            )
        )

        #expect(effect.definition == MapSceneOfflineRegionDefinition(
            styleURI: "https://example.com/tiles/styles/offline/style.json",
            bounds: RegionBounds(north: 5.0, east: 6.0, south: 4.0, west: 3.0),
            selectedSourceIDs: ["contours"],
            maximumZoom: 25.5
        ))
        #expect(effect.cameraAction == .fitBounds(RegionBounds(north: 5.0, east: 6.0, south: 4.0, west: 3.0)))
    }
}
