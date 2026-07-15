import Foundation
import Testing
@testable import yama

@MainActor
struct OfflineRegionPersistenceTests {
    @Test func parseOfflineRegionMetadataReadsFullContract() {
        let metadata = parseOfflineRegionMetadata(
            """
            {
              "region_id": "r1",
              "source_region_id": "src",
              "source_region_name": "Snowy",
              "user_label": "Mine",
              "url": "https://example.com/style.json",
              "style_id": "style-1",
              "selected_source_ids": ["roads", "poi"],
              "is_default_region": true,
              "is_hidden": true,
              "bounds": { "latN": 1.0, "lonE": 2.0, "latS": 0.0, "lonW": -1.0 }
            }
            """
        )

        #expect(metadata.regionID == "r1")
        #expect(metadata.sourceRegionID == "src")
        #expect(metadata.sourceRegionName == "Snowy")
        #expect(metadata.userLabel == "Mine")
        #expect(metadata.url == "https://example.com/style.json")
        #expect(metadata.styleID == "style-1")
        #expect(metadata.selectedSourceIDs == ["roads", "poi"])
        #expect(metadata.isDefaultRegion)
        #expect(metadata.isHidden)
        #expect(metadata.bounds == RegionBounds(north: 1, east: 2, south: 0, west: -1))
    }

    @Test func parseOfflineRegionMetadataReturnsEmptyMetadataForMalformedJson() {
        let metadata = parseOfflineRegionMetadata("{bad json")

        #expect(metadata == OfflineRegionMetadata())
    }

    @Test func renameOfflineRegionMetadataUserLabelUpdatesOnlyUserLabel() throws {
        let renamed = try #require(renameOfflineRegionMetadataUserLabel(
            metadataJSON: #"{"region_id":"r1","source_region_id":"src","source_region_name":"Snowy","user_label":"Old","style_id":"style-1","is_hidden":false}"#,
            userLabel: "New Name"
        ))
        let metadata = try #require(decodeOfflineRegionMetadata(renamed))

        #expect(metadata.regionID == "r1")
        #expect(metadata.sourceRegionID == "src")
        #expect(metadata.sourceRegionName == "Snowy")
        #expect(metadata.userLabel == "New Name")
        #expect(metadata.styleID == "style-1")
        #expect(!metadata.isHidden)
    }

    @Test func hiddenDefaultMetadataContractMatchesAndroidRules() throws {
        let metadataJSON = try #require(buildHiddenDefaultOfflineRegionMetadata(
            sourceRegionID: "alpine",
            sourceRegionName: "Alpine",
            styleURI: "https://example.com/v1/tiles/styles/terrain/style.json",
            styleID: "terrain",
            bounds: RegionBounds(north: 5, east: 6, south: 4, west: 3)
        ))
        let metadata = try #require(decodeOfflineRegionMetadata(metadataJSON))

        #expect(metadata.regionID == "region-default-alpine")
        #expect(metadata.sourceRegionID == "alpine")
        #expect(metadata.sourceRegionName == "Alpine")
        #expect(metadata.userLabel == "region-default-alpine")
        #expect(metadata.url == "https://example.com/v1/tiles/styles/terrain/style.json")
        #expect(metadata.styleID == "terrain")
        #expect(metadata.selectedSourceIDs.isEmpty)
        #expect(metadata.isDefaultRegion)
        #expect(metadata.isHidden)
        #expect(metadata.bounds == RegionBounds(north: 5, east: 6, south: 4, west: 3))
    }

    @Test func visibleMetadataContractMatchesAndroidRules() throws {
        let metadataJSON = try #require(buildVisibleOfflineRegionMetadata(
            regionID: "pack-1",
            sourceRegionID: "alpine",
            sourceRegionName: "Alpine",
            userLabel: "My Pack",
            styleURI: "https://example.com/v1/tiles/filteredstyle/terrain?source=roads",
            styleID: "terrain",
            selectedSourceIDs: ["roads", "poi"],
            bounds: RegionBounds(north: 5, east: 6, south: 4, west: 3)
        ))
        let metadata = try #require(decodeOfflineRegionMetadata(metadataJSON))

        #expect(metadata.regionID == "pack-1")
        #expect(metadata.sourceRegionID == "alpine")
        #expect(metadata.sourceRegionName == "Alpine")
        #expect(metadata.userLabel == "My Pack")
        #expect(metadata.url == "https://example.com/v1/tiles/filteredstyle/terrain?source=roads")
        #expect(metadata.styleID == "terrain")
        #expect(metadata.selectedSourceIDs == ["roads", "poi"])
        #expect(!metadata.isDefaultRegion)
        #expect(!metadata.isHidden)
        #expect(metadata.bounds == RegionBounds(north: 5, east: 6, south: 4, west: 3))
    }
}
