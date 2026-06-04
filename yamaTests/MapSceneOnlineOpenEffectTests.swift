import Testing
@testable import yama

@MainActor
struct MapSceneOnlineOpenEffectTests {
    @Test func sameConcreteMapKeyRestoresSavedCamera() throws {
        let region = NavRegion(
            id: "region-1",
            name: "Region One",
            bounds: RegionBounds(north: 1, east: 1, south: 0, west: 0),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let previousMapOpenKey = try #require(MapOpenKey(onlineRegionID: "region-1"))
        let savedCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 0,
            pitch: 0
        )

        let effect = try #require(
            resolveOnlineRegionOpenEffect(
                onlineRegion: region,
                baseMapStyles: [],
                previousMapOpenKey: previousMapOpenKey,
                savedCamera: savedCamera
            )
        )

        #expect(effect.mapOpenKey == previousMapOpenKey)
        #expect(effect.setsMapConnected)
        #expect(effect.styleSelection == nil)
        #expect(effect.cameraAction == .restore(savedCamera))
    }

    @Test func differentMapKeyFitsRegionBounds() throws {
        let region = NavRegion(
            id: "region-2",
            name: "Region Two",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )
        let previousMapOpenKey = try #require(MapOpenKey(onlineRegionID: "region-1"))
        let savedCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 0,
            pitch: 0
        )

        let effect = try #require(
            resolveOnlineRegionOpenEffect(
                onlineRegion: region,
                baseMapStyles: [],
                previousMapOpenKey: previousMapOpenKey,
                savedCamera: savedCamera
            )
        )

        #expect(effect.mapOpenKey.rawValue == "online:region-2")
        #expect(effect.cameraAction == .fitBounds(region.bounds!))
    }

    @Test func missingBoundsAndNoSavedCameraProducesNoCameraAction() throws {
        let region = NavRegion(
            id: "region-3",
            name: "Region Three",
            bounds: nil,
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil
        )

        let effect = try #require(
            resolveOnlineRegionOpenEffect(
                onlineRegion: region,
                baseMapStyles: [],
                previousMapOpenKey: nil,
                savedCamera: nil
            )
        )

        #expect(effect.cameraAction == .none)
    }
}
