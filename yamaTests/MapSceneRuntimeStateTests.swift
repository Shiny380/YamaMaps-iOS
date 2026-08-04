import CoreLocation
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
            styleID: "terrain",
            parsedTileSettings: tileSettings,
            parsedLayerGroups: layerGroups,
            parsedLayerGroupOrder: ["roads"]
        )

        #expect(updated.selectedStyleID == "terrain")
        #expect(updated.requestedStyleURI == "https://example.com/terrain.json")
        #expect(updated.loadedStyleURI == "https://example.com/terrain.json")
        #expect(updated.tileSettings == tileSettings)
        #expect(updated.layerGroups == layerGroups)
        #expect(updated.layerGroupOrder == ["roads"])
    }

    @Test func orderedLayerGroupsFollowStoredLayerGroupOrder() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json",
            loadedStyleURI: "https://example.com/terrain.json",
            layerGroups: [
                "hillshade": LayerGroup(id: "hillshade", label: "Hillshade", layers: [StyleLayer(id: "hillshade-layer")], avoidOverlap: true),
                "slope-angle": LayerGroup(id: "slope-angle", label: "Slope Angle", layers: [StyleLayer(id: "slope-layer")], avoidOverlap: true),
                "aspect": LayerGroup(id: "aspect", label: "Aspect", layers: [StyleLayer(id: "aspect-layer")], avoidOverlap: true)
            ],
            layerGroupOrder: ["aspect", "hillshade", "slope-angle"]
        )

        #expect(bucket.orderedLayerGroups.map(\.id) == ["aspect", "hillshade", "slope-angle"])
    }

    @Test func orderedLayerGroupsSortsUnorderedFallbackIDs() {
        let groups = [
            "zeta": LayerGroup(id: "zeta", label: "Zeta", layers: []),
            "aspect": LayerGroup(id: "aspect", label: "Aspect", layers: []),
            "hiking": LayerGroup(id: "hiking", label: "Hiking", layers: [])
        ]

        #expect(resolveOrderedLayerGroups(
            layerGroups: groups,
            layerGroupOrder: ["hiking"]
        ).map(\.id) == ["hiking", "aspect", "zeta"])
    }

    @Test func withRequestedStyleKeepsLoadedRuntimeWhenURIIsUnchanged() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json",
            loadedStyleURI: "https://example.com/terrain.json",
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
        #expect(!updated.tileSettings.isEmpty)
        #expect(!updated.layerGroups.isEmpty)
    }

    @Test func clearingRequestedStylePreservesSelectedStyleIDButClearsLoadedRuntime() {
        let bucket = StyleStateBucket(
            selectedStyleID: "terrain",
            requestedStyleURI: "https://example.com/terrain.json",
            loadedStyleURI: "https://example.com/terrain.json",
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
        #expect(cleared.tileSettings.isEmpty)
        #expect(cleared.layerGroups.isEmpty)
    }

    @Test func locationPermissionStateMapsCoreLocationStatuses() {
        #expect(MapLocationPermissionState(authorizationStatus: .notDetermined) == .notDetermined)
        #expect(MapLocationPermissionState(authorizationStatus: .restricted) == .restricted)
        #expect(MapLocationPermissionState(authorizationStatus: .denied) == .denied)
        #expect(MapLocationPermissionState(authorizationStatus: .authorizedWhenInUse) == .authorizedWhenInUse)
        #expect(MapLocationPermissionState(authorizationStatus: .authorizedAlways) == .authorizedAlways)
        #expect(MapLocationPermissionState.authorizedWhenInUse.isAuthorized)
        #expect(MapLocationPermissionState.authorizedAlways.isAuthorized)
        #expect(MapLocationPermissionState.denied.isAuthorized == false)
    }

    @Test func currentLocationNormalizesInvalidMeasurements() {
        let location = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: -1,
            horizontalAccuracyMeters: -1,
            altitudeMeters: .infinity,
            courseDegrees: -1,
            speedMetersPerSecond: -.infinity,
            sourceDescription: "  \n"
        )

        #expect(location.capturedAtUptimeSeconds == nil)
        #expect(location.horizontalAccuracyMeters == nil)
        #expect(location.altitudeMeters == nil)
        #expect(location.courseDegrees == nil)
        #expect(location.speedMetersPerSecond == nil)
        #expect(location.sourceDescription == nil)
    }

    @Test func currentLocationBuildsFromCoreLocationSnapshot() {
        let coreLocation = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: -36.4560494, longitude: 148.2636783),
            altitude: 123.4,
            horizontalAccuracy: 4.5,
            verticalAccuracy: 6.7,
            course: 182,
            speed: 2.3,
            timestamp: Date(timeIntervalSince1970: 200)
        )

        let location = MapCurrentLocation(location: coreLocation, sourceDescription: " Core Location ", capturedAtUptimeSeconds: 500)

        #expect(location.latitude == -36.4560494)
        #expect(location.longitude == 148.2636783)
        #expect(location.timestamp == Date(timeIntervalSince1970: 200))
        #expect(location.capturedAtUptimeSeconds == 500)
        #expect(location.horizontalAccuracyMeters == 4.5)
        #expect(location.altitudeMeters == 123.4)
        #expect(location.courseDegrees == 182)
        #expect(location.speedMetersPerSecond == 2.3)
        #expect(location.sourceDescription == "Core Location")
    }

    @Test func freshLocationPolicyMatchesAndroidThresholds() {
        #expect(
            MapLocationFreshnessPolicy.isFresh(
                locationProvider: "Core Location",
                horizontalAccuracyMeters: 100,
                capturedAtUptimeSeconds: 10,
                nowUptimeSeconds: 25
            )
        )
        #expect(
            MapLocationFreshnessPolicy.isFresh(
                locationProvider: nil,
                horizontalAccuracyMeters: 10,
                capturedAtUptimeSeconds: 10,
                nowUptimeSeconds: 20
            ) == false
        )
        #expect(
            MapLocationFreshnessPolicy.isFresh(
                locationProvider: "Core Location",
                horizontalAccuracyMeters: 101,
                capturedAtUptimeSeconds: 10,
                nowUptimeSeconds: 20
            ) == false
        )
        #expect(
            MapLocationFreshnessPolicy.isFresh(
                locationProvider: "Core Location",
                horizontalAccuracyMeters: 10,
                capturedAtUptimeSeconds: 10,
                nowUptimeSeconds: 26
            ) == false
        )
        #expect(
            MapLocationFreshnessPolicy.isFresh(
                locationProvider: "Core Location",
                horizontalAccuracyMeters: 10,
                capturedAtUptimeSeconds: 0,
                nowUptimeSeconds: 10
            ) == false
        )
        #expect(
            MapLocationFreshnessPolicy.isFresh(
                locationProvider: "Core Location",
                horizontalAccuracyMeters: 10,
                capturedAtUptimeSeconds: 20,
                nowUptimeSeconds: 10
            ) == false
        )
    }

    @Test func currentLocationFreshnessUsesSameThresholds() {
        let fresh = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 100,
            sourceDescription: "Core Location"
        )
        let stale = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            capturedAtUptimeSeconds: 10,
            horizontalAccuracyMeters: 100,
            sourceDescription: "Core Location"
        )

        #expect(fresh.isFresh(nowUptimeSeconds: 25))
        #expect(stale.isFresh(nowUptimeSeconds: 26) == false)
    }

    @Test func followModeCyclesThroughTrackingStates() {
        let tracking = MapFollowMode.none.advancing()
        let trackingCompass = tracking.advancing()
        let none = trackingCompass.advancing()

        #expect(MapFollowMode.none.isTrackingActive == false)
        #expect(tracking == .tracking)
        #expect(tracking.isTrackingActive)
        #expect(tracking.usesCompassHeading == false)
        #expect(trackingCompass == .trackingCompass)
        #expect(trackingCompass.usesCompassHeading)
        #expect(none == .none)
        #expect(trackingCompass.resetting() == .none)
    }

    @Test func passiveLocationStateTracksHealthAndRestartToken() {
        let started = MapPassiveLocationState().markingHealthy()
        let failed = started.markingFailure()
        let retried = failed.requestingRestartIfNeeded(hasPermission: true)

        #expect(started.isHealthy)
        #expect(started.restartToken == 0)
        #expect(failed.isHealthy == false)
        #expect(failed.restartToken == 0)
        #expect(retried.isHealthy == false)
        #expect(retried.restartToken == 1)
        #expect(retried.requestingRestartIfNeeded(hasPermission: false) == retried)
        #expect(started.requestingRestartIfNeeded(hasPermission: true) == started)
    }

    @Test func locationStateTracksPermissionAndResolvedLocation() {
        let state = MapLocationState()
        let resolvedLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 300),
            horizontalAccuracyMeters: 8
        )

        let updated = state
            .updatingPermission(.authorizedWhenInUse)
            .updatingCurrentLocation(resolvedLocation)
            .updatingPassiveLocation(MapPassiveLocationState(isHealthy: true, restartToken: 2))
            .updatingFollowMode(.tracking)

        #expect(state.hasPermission == false)
        #expect(state.hasResolvedLocation == false)
        #expect(state.passiveLocation == MapPassiveLocationState())
        #expect(updated.permission == .authorizedWhenInUse)
        #expect(updated.hasPermission)
        #expect(updated.currentLocation == resolvedLocation)
        #expect(updated.hasResolvedLocation)
        #expect(updated.passiveLocation == MapPassiveLocationState(isHealthy: true, restartToken: 2))
        #expect(updated.followMode == .tracking)
    }

    @Test func locationStatePermissionLossMarksPassiveFeedUnhealthy() {
        let state = MapLocationState(
            permission: .authorizedWhenInUse,
            currentLocation: nil,
            passiveLocation: MapPassiveLocationState(isHealthy: true, restartToken: 4),
            followMode: .trackingCompass
        )

        let updated = state.updatingPermission(.denied)

        #expect(updated.permission == .denied)
        #expect(updated.passiveLocation.isHealthy == false)
        #expect(updated.passiveLocation.restartToken == 4)
        #expect(updated.followMode == .none)
    }

    @Test func bearingBoxStateTracksExpansionCameraAndCompass() {
        let camera = SavedMapCamera(
            latitude: -36.4560494,
            longitude: 148.2636783,
            zoom: 9,
            bearing: 15,
            pitch: 5
        )
        let state = MapBearingBoxState(
            isExpanded: false,
            compassHeadingDegrees: -10,
            camera: nil,
            mapElevationMeters: .infinity
        )
        let updated = state
            .togglingExpanded()
            .updatingCompassHeading(725)
            .updatingCamera(camera)
            .updatingMapElevation(1234.5)

        #expect(state.isExpanded == false)
        #expect(state.compassHeadingDegrees == 350)
        #expect(state.mapElevationMeters == nil)
        #expect(updated.isExpanded)
        #expect(updated.compassHeadingDegrees == 5)
        #expect(updated.camera == camera)
        #expect(updated.mapElevationMeters == 1234.5)
    }

    @Test func runtimeCarriesLocationState() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let location = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 400),
            horizontalAccuracyMeters: 5
        )
        let locationState = MapLocationState(
            permission: .authorizedWhenInUse,
            currentLocation: location,
            passiveLocation: MapPassiveLocationState(isHealthy: true, restartToken: 3),
            followMode: .trackingCompass
        )

        let bearingBoxState = MapBearingBoxState(
            isExpanded: true,
            compassHeadingDegrees: 270,
            camera: SavedMapCamera(
                latitude: -36.4,
                longitude: 148.2,
                zoom: 10,
                bearing: 20,
                pitch: 10
            ),
            mapElevationMeters: 512.3
        )

        let state = MapSceneRuntimeState(
            selectedTarget: .online(target),
            locationState: locationState,
            bearingBoxState: bearingBoxState
        )

        #expect(state.locationState == locationState)
        #expect(state.locationState.hasPermission)
        #expect(state.locationState.currentLocation == location)
        #expect(state.locationState.passiveLocation == MapPassiveLocationState(isHealthy: true, restartToken: 3))
        #expect(state.locationState.followMode == .trackingCompass)
        #expect(state.bearingBoxState == bearingBoxState)
        #expect(state.bearingBoxState.isExpanded)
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
