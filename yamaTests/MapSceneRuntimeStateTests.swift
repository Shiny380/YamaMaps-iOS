import Foundation
import Testing
@testable import yama

@MainActor
struct MapSceneRuntimeStateTests {
    @Test func runtimeDefaultsToOnlineModeWithoutOfflineTarget() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let state = MapSceneRuntimeState(selectedTarget: .online(target))

        #expect(state.mode == .online)
    }

    @Test func runtimeUsesOfflineModeAndOfflineBucketForOfflineTarget() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-42",
                sourceRegionID: "region-1"
            )
        )
        let onlineBucket = StyleStateBucket(selectedStyleID: "online-style", requestedStyleURI: "https://example.com/online.json")
        let offlineBucket = StyleStateBucket(selectedStyleID: "offline-style", requestedStyleURI: "asset://offline.json")
        let state = MapSceneRuntimeState(
            selectedTarget: .offline(target),
            onlineStyleBucket: onlineBucket,
            offlineStyleBucket: offlineBucket
        )

        #expect(state.mode == .offline)
        #expect(state.activeStyleBucket == offlineBucket)
    }

    @Test func activeStyleBucketUsesOnlineBucketForOnlineTarget() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let onlineBucket = StyleStateBucket(selectedStyleID: "online-style", requestedStyleURI: "https://example.com/online.json")
        let offlineBucket = StyleStateBucket(selectedStyleID: "offline-style", requestedStyleURI: "asset://offline.json")
        let state = MapSceneRuntimeState(
            selectedTarget: .online(target),
            onlineStyleBucket: onlineBucket,
            offlineStyleBucket: offlineBucket
        )

        #expect(state.activeStyleBucket == onlineBucket)
    }

    @Test func withRequestedStyleReplacesLoadedStyleWhenURIChanges() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json",
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: "{\"version\":8}",
            tileSettings: [
                "roads": TileSource(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                )
            ],
            layerGroups: [
                "roads": LayerGroup(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                )
            ]
        )

        let updated = bucket.withRequestedStyle(
            ResolvedStyleSelection(
                styleID: "satellite",
                styleURI: "https://example.com/satellite.json"
            )
        )

        #expect(updated.selectedStyleID == "satellite")
        #expect(updated.requestedStyleURI == "https://example.com/satellite.json")
        #expect(updated.loadedStyleURI == nil)
        #expect(updated.loadedStyleJSON == nil)
        #expect(updated.tileSettings.isEmpty)
        #expect(updated.layerGroups.isEmpty)
    }

    @Test func withLoadedStyleStoresParsedRuntimeData() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json"
        )
        let tileSettings = [
            "roads": TileSource(
                id: "roads",
                label: "Roads",
                layers: [StyleLayer(id: "roads-line")]
            )
        ]
        let layerGroups = [
            "roads": LayerGroup(
                id: "roads",
                label: "Roads",
                layers: [StyleLayer(id: "roads-line")],
                opacity: 0.8
            )
        ]

        let updated = bucket.withLoadedStyle(
            styleURI: "https://example.com/terrain.json",
            styleJSON: "{\"version\":8}",
            styleID: "terrain",
            parsedTileSettings: tileSettings,
            parsedLayerGroups: layerGroups
        )

        #expect(updated.selectedStyleID == "terrain")
        #expect(updated.requestedStyleURI == "https://example.com/terrain.json")
        #expect(updated.loadedStyleURI == "https://example.com/terrain.json")
        #expect(updated.loadedStyleJSON == "{\"version\":8}")
        #expect(updated.tileSettings == tileSettings)
        #expect(updated.layerGroups == layerGroups)
    }

    @Test func withRequestedStyleKeepsLoadedRuntimeWhenURIIsUnchanged() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json",
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: "{\"version\":8}",
            tileSettings: [
                "roads": TileSource(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                )
            ],
            layerGroups: [
                "roads": LayerGroup(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                )
            ]
        )

        let updated = bucket.withRequestedStyle(
            ResolvedStyleSelection(
                styleID: "satellite",
                styleURI: "https://example.com/terrain.json"
            )
        )

        #expect(updated.selectedStyleID == "satellite")
        #expect(updated.requestedStyleURI == "https://example.com/terrain.json")
        #expect(updated.loadedStyleURI == "https://example.com/terrain.json")
        #expect(updated.loadedStyleJSON == "{\"version\":8}")
        #expect(!updated.tileSettings.isEmpty)
        #expect(!updated.layerGroups.isEmpty)
    }

    @Test func clearingRequestedStylePreservesSelectedStyleIDButClearsLoadedRuntime() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json",
            loadedStyleURI: "https://example.com/terrain.json",
            loadedStyleJSON: "{\"version\":8}",
            tileSettings: [
                "roads": TileSource(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                )
            ],
            layerGroups: [
                "roads": LayerGroup(
                    id: "roads",
                    label: "Roads",
                    layers: [StyleLayer(id: "roads-line")]
                )
            ]
        )

        let cleared = bucket.clearingRequestedStyle()

        #expect(cleared.selectedStyleID == "terrain")
        #expect(cleared.requestedStyleURI == nil)
        #expect(cleared.loadedStyleURI == nil)
        #expect(cleared.loadedStyleJSON == nil)
        #expect(cleared.tileSettings.isEmpty)
        #expect(cleared.layerGroups.isEmpty)
    }

    @Test func mapAndCameraReferenceBoxesRetainAssignedState() {
        let mapView = NSObject()
        let controller = NSObject()
        let savedCamera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 0,
            pitch: 0
        )
        let observedCamera = SavedMapCamera(
            latitude: -36.4,
            longitude: 148.2,
            zoom: 10,
            bearing: 15,
            pitch: 20
        )
        let mapReferences = MapSceneNativeMapReferences()
        let cameraReferences = MapSceneCameraReferences()

        mapReferences.mapView = mapView
        mapReferences.mapController = controller
        cameraReferences.savedCamera = savedCamera
        cameraReferences.observedCamera = observedCamera
        cameraReferences.bearingBoxCamera = observedCamera

        #expect(mapReferences.mapView === mapView)
        #expect(mapReferences.mapController === controller)
        #expect(cameraReferences.savedCamera == savedCamera)
        #expect(cameraReferences.observedCamera == observedCamera)
        #expect(cameraReferences.bearingBoxCamera == observedCamera)
    }
}
