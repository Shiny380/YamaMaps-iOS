import Testing
@testable import yama

@MainActor
struct MapSceneCameraListenerBridgeTests {
    @Test func moveMirrorsCameraIntoObservedAndBearingState() throws {
        let references = MapSceneCameraReferences()
        let bridge = MapSceneCameraListenerBridge(
            cameraReferences: references,
            currentMapOpenKey: { nil },
            saveCamera: { _, _ in }
        )
        let movedCamera = SavedMapCamera(
            latitude: -36.4,
            longitude: 148.2,
            zoom: 10,
            bearing: 15,
            pitch: 20
        )

        bridge.handleCameraMove(movedCamera)

        #expect(references.observedCamera == movedCamera)
        #expect(references.bearingBoxCamera == movedCamera)
        #expect(references.savedCamera == nil)
    }

    @Test func idleMirrorsCameraAndPersistsForCurrentMapOpenKey() throws {
        let references = MapSceneCameraReferences()
        let mapOpenKey = try #require(MapOpenKey(onlineRegionID: "region-1"))
        var persistedMapOpenKey: MapOpenKey?
        var persistedCamera: SavedMapCamera?
        let bridge = MapSceneCameraListenerBridge(
            cameraReferences: references,
            currentMapOpenKey: { mapOpenKey },
            saveCamera: { key, camera in
                persistedMapOpenKey = key
                persistedCamera = camera
            }
        )
        let idleCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 12,
            pitch: 25
        )

        bridge.handleCameraIdle(idleCamera)

        #expect(references.savedCamera == idleCamera)
        #expect(references.observedCamera == idleCamera)
        #expect(references.bearingBoxCamera == idleCamera)
        #expect(persistedMapOpenKey == mapOpenKey)
        #expect(persistedCamera == idleCamera)
    }

    @Test func gestureMoveBeginResetsTrackingOnlyWhenTrackingIsActive() {
        let references = MapSceneCameraReferences()
        var resetCount = 0
        let bridge = MapSceneCameraListenerBridge(
            cameraReferences: references,
            currentMapOpenKey: { nil },
            saveCamera: { _, _ in },
            isTrackingActive: { true },
            onTrackingReset: { resetCount += 1 }
        )
        let inactiveBridge = MapSceneCameraListenerBridge(
            cameraReferences: references,
            currentMapOpenKey: { nil },
            saveCamera: { _, _ in },
            isTrackingActive: { false },
            onTrackingReset: { resetCount += 100 }
        )

        bridge.handleGestureMoveBegin()
        inactiveBridge.handleGestureMoveBegin()

        #expect(resetCount == 1)
    }
}
