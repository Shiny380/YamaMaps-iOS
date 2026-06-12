import Foundation
import Testing
@testable import yama

struct AvailableRegionsTreeTests {
    @Test func rootWrapsProvidersAsSyntheticNodes() {
        let tree = AvailableRegionsTree(providers: [
            MapRegionProvider(
                id: "yama_maps",
                name: "Yama Maps",
                navRegions: [
                    NavRegion(
                        id: "kosciuszko",
                        name: "Kosciuszko",
                        bounds: nil,
                        available: true,
                        subRegions: [],
                        availableStyleIDs: [],
                        defaultStyleID: nil,
                        info: nil
                    )
                ]
            )
        ])

        let root = tree.root

        #expect(root?.name == "Regions")
        #expect(root?.subRegions.count == 1)
        #expect(root?.subRegions.first?.id == "__provider__yama_maps")
        #expect(root?.subRegions.first?.name == "Yama Maps")
        #expect(root?.subRegions.first?.subRegions.first?.name == "Kosciuszko")
    }

    @Test func availableLeafRegionsExcludeUnavailableAndBlankIDs() {
        let tree = AvailableRegionsTree(providers: [
            MapRegionProvider(
                id: "provider-1",
                name: "Provider",
                navRegions: [
                    NavRegion(
                        id: "",
                        name: "Missing ID",
                        bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
                        available: true,
                        subRegions: [],
                        availableStyleIDs: [],
                        defaultStyleID: nil,
                        info: nil
                    ),
                    NavRegion(
                        id: "hidden",
                        name: "Hidden",
                        bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
                        available: false,
                        subRegions: [],
                        availableStyleIDs: [],
                        defaultStyleID: nil,
                        info: nil
                    ),
                    NavRegion(
                        id: "leaf-1",
                        name: "Leaf 1",
                        bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
                        available: true,
                        subRegions: [],
                        availableStyleIDs: [],
                        defaultStyleID: nil,
                        info: nil
                    )
                ]
            )
        ])

        #expect(tree.availableLeafRegions.map(\.id) == ["leaf-1"])
    }
}
