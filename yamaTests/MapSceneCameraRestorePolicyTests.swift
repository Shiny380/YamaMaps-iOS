import Testing
@testable import yama

@MainActor
struct MapSceneCameraRestorePolicyTests {
    @Test func usesSavedCameraForCurrentMapFirst() throws {
        let currentMapOpenKey = try #require(MapOpenKey(onlineRegionID: "region-1"))
        let currentMapCamera = SavedMapCamera(
            latitude: -36.1,
            longitude: 148.1,
            zoom: 11,
            bearing: 20,
            pitch: 30
        )
        let fallbackCamera = SavedMapCamera(
            latitude: -35,
            longitude: 149,
            zoom: 7,
            bearing: 5,
            pitch: 10
        )

        let resolved = resolveInitialMapSceneCamera(
            currentMapOpenKey: currentMapOpenKey,
            lastViewedCamera: fallbackCamera,
            savedCamerasByMapKey: [currentMapOpenKey.rawValue: currentMapCamera]
        )

        #expect(resolved == currentMapCamera)
    }

    @Test func fallsBackToLastViewedCameraWhenCurrentMapHasNoSavedCamera() throws {
        let currentMapOpenKey = try #require(MapOpenKey(onlineRegionID: "region-2"))
        let fallbackCamera = SavedMapCamera(
            latitude: -35,
            longitude: 149,
            zoom: 7,
            bearing: 5,
            pitch: 10
        )

        let resolved = resolveInitialMapSceneCamera(
            currentMapOpenKey: currentMapOpenKey,
            lastViewedCamera: fallbackCamera,
            savedCamerasByMapKey: [:]
        )

        #expect(resolved == fallbackCamera)
    }

    @Test func fallsBackToDefaultCameraWhenNothingPersisted() {
        let resolved = resolveInitialMapSceneCamera(
            currentMapOpenKey: nil,
            lastViewedCamera: nil,
            savedCamerasByMapKey: [:]
        )

        #expect(resolved == defaultMapSceneCamera)
    }
}
