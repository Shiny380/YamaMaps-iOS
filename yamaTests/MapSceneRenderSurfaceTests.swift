import CoreGraphics
import Testing
@testable import yama

@MainActor
struct MapSceneRenderSurfaceTests {

    @Test func sessionGatesOnlyInitialOnlineStyle() {
        #expect(shouldWaitForOnlineMapAuthentication(
            mode: .online, isSessionHealthy: false, hasStartedOnlineStyle: false
        ))
        #expect(!shouldWaitForOnlineMapAuthentication(
            mode: .online, isSessionHealthy: true, hasStartedOnlineStyle: false
        ))
        #expect(!shouldWaitForOnlineMapAuthentication(
            mode: .online, isSessionHealthy: false, hasStartedOnlineStyle: true
        ))
        #expect(!shouldWaitForOnlineMapAuthentication(
            mode: .offline, isSessionHealthy: false, hasStartedOnlineStyle: false
        ))
    }

    @Test func resumingOrRecoveringAuthReloadsTheExistingStyle() {
        let uri = "https://example.com/v1/tiles/styles/terrain/style.json"
        #expect(shouldReloadMapStyleAfterRecovery(
            requestedStyleURL: uri, canRequestStyle: true, isForeground: true,
            requestedNewStyle: false, resumed: true, authRecovered: false
        ))
        #expect(shouldReloadMapStyleAfterRecovery(
            requestedStyleURL: uri, canRequestStyle: true, isForeground: true,
            requestedNewStyle: false, resumed: false, authRecovered: true
        ))
        #expect(!shouldReloadMapStyleAfterRecovery(
            requestedStyleURL: uri, canRequestStyle: false, isForeground: true,
            requestedNewStyle: false, resumed: true, authRecovered: true
        ))
        #expect(!shouldReloadMapStyleAfterRecovery(
            requestedStyleURL: uri, canRequestStyle: true, isForeground: true,
            requestedNewStyle: true, resumed: true, authRecovered: true
        ))
        #expect(!shouldReloadMapStyleAfterRecovery(
            requestedStyleURL: uri, canRequestStyle: true, isForeground: false,
            requestedNewStyle: false, resumed: true, authRecovered: true
        ))
    }

    @Test func retriesAreBoundedAndRequireAnActiveStyle() {
        let uri = "https://example.com/style.json"
        #expect(mayRetryMapStyle(
            isForeground: true, canRequestStyle: true, requestedStyleURL: uri, attempts: 2
        ))
        #expect(!mayRetryMapStyle(
            isForeground: true, canRequestStyle: true, requestedStyleURL: uri, attempts: 3
        ))
        #expect(!mayRetryMapStyle(
            isForeground: false, canRequestStyle: true, requestedStyleURL: uri, attempts: 0
        ))
        #expect(!mayRetryMapStyle(
            isForeground: true, canRequestStyle: false, requestedStyleURL: uri, attempts: 0
        ))
        #expect(!mayRetryMapStyle(
            isForeground: true, canRequestStyle: true, requestedStyleURL: nil, attempts: 0
        ))
    }

    @Test func initialOnlineStyleWaitsForAuthButOfflineDoesNot() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "r1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: 0, longitude: 0, zoom: 4, bearing: 0, pitch: 0)
        )
        let waiting = MapSceneRenderSurfaceState(
            input: input,
            canLoadOnlineStyle: false,
            hasStartedOnlineStyle: false,
            isForeground: true
        )
        #expect(waiting.mode == .online)
        #expect(!waiting.canLoadOnlineStyle)
        #expect(!waiting.hasStartedOnlineStyle)

        let started = MapSceneRenderSurfaceState(
            input: input,
            canLoadOnlineStyle: false,
            hasStartedOnlineStyle: true
        )
        #expect(started.hasStartedOnlineStyle)
    }

    @Test func regionOpenFitLockRunsForFittedAndRestoredCameras() {
        let bounds = RegionBounds(north: 2, east: 2, south: 1, west: 1)
        let savedCamera = SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)

        #expect(shouldFitAndLockRegionCamera(cameraAction: .fitBounds(bounds), activeRegionBounds: bounds))
        #expect(shouldFitAndLockRegionCamera(cameraAction: .restore(savedCamera), activeRegionBounds: bounds))
        #expect(!shouldFitAndLockRegionCamera(cameraAction: .none, activeRegionBounds: bounds))
        #expect(!shouldFitAndLockRegionCamera(cameraAction: .fitBounds(bounds), activeRegionBounds: nil))
        #expect(!shouldFitAndLockRegionCamera(cameraAction: .restore(savedCamera), activeRegionBounds: nil))
    }

    @Test func regionOpenFitDefersUntilMapHasLaidOut() {
        #expect(!canApplyRegionOpenCameraFit(mapSize: .zero))
        #expect(!canApplyRegionOpenCameraFit(mapSize: CGSize(width: 320, height: 0)))
        #expect(canApplyRegionOpenCameraFit(mapSize: CGSize(width: 320, height: 480)))
    }

    @Test func onlyWaitsForActiveRegionFitLock() {
        #expect(!isRegionOpenCameraPending(
            pendingRegionOpenToken: "online:region-1#1",
            regionOpenToken: "online:region-1#1",
            isFitLockPending: false
        ))
        #expect(isRegionOpenCameraPending(
            pendingRegionOpenToken: "online:region-1#1",
            regionOpenToken: "online:region-1#1",
            isFitLockPending: true
        ))
        #expect(!isRegionOpenCameraPending(
            pendingRegionOpenToken: "online:region-1#1",
            regionOpenToken: "online:region-2#1",
            isFitLockPending: true
        ))
    }

    @Test func mapCameraPaddingUsesSharedVisualPoints() {
        #expect(mapCameraPaddingPoints == 24)
    }

    @Test func cameraTargetBoundsApplyOnRegionChangeOrForcedRender() {
        let bounds = RegionBounds(north: 2, east: 2, south: 1, west: 1)
        let otherBounds = RegionBounds(north: 3, east: 3, south: 2, west: 2)

        #expect(!shouldApplyCameraTargetBounds(
            force: false,
            activeRegionBounds: nil,
            lastAppliedCameraTargetBounds: nil
        ))
        #expect(shouldApplyCameraTargetBounds(
            force: false,
            activeRegionBounds: bounds,
            lastAppliedCameraTargetBounds: nil
        ))
        #expect(!shouldApplyCameraTargetBounds(
            force: false,
            activeRegionBounds: bounds,
            lastAppliedCameraTargetBounds: bounds
        ))
        #expect(shouldApplyCameraTargetBounds(
            force: false,
            activeRegionBounds: otherBounds,
            lastAppliedCameraTargetBounds: bounds
        ))
        #expect(shouldApplyCameraTargetBounds(
            force: false,
            activeRegionBounds: nil,
            lastAppliedCameraTargetBounds: bounds
        ))
        #expect(shouldApplyCameraTargetBounds(
            force: true,
            activeRegionBounds: bounds,
            lastAppliedCameraTargetBounds: bounds
        ))
    }

    @Test func regionFitDoesNotPublishIntermediateCameraCallbacks() {
        #expect(!shouldPublishCameraCallbacks(regionFitLockPending: true))
        #expect(shouldPublishCameraCallbacks(regionFitLockPending: false))
    }

    @Test func geometryCameraRequestWaitsForRegionFitZoomLock() {
        #expect(shouldDeferGeometryCameraRequest(regionFitLockPending: true))
        #expect(!shouldDeferGeometryCameraRequest(regionFitLockPending: false))
    }

    @Test func contentCameraRequestBlocksStaleInitialCameraRestore() {
        let savedCamera = SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)
        let contentCamera = SavedMapCamera(latitude: -35, longitude: 149, zoom: 14, bearing: 0, pitch: 0)

        #expect(!shouldApplyInitialMapCamera(
            force: false,
            lastAppliedCamera: contentCamera,
            initialCamera: savedCamera,
            hasGeometryCameraRequest: true
        ))
        #expect(shouldApplyInitialMapCamera(
            force: false,
            lastAppliedCamera: contentCamera,
            initialCamera: savedCamera,
            hasGeometryCameraRequest: false
        ))
    }

    @Test func drawingOverlayWaitsForActiveMapStyle() {
        #expect(!shouldRenderDrawingMapOverlay(
            isDrawingCanvasVisible: true,
            isDrawingOverlayReady: false
        ))
        #expect(shouldRenderDrawingMapOverlay(
            isDrawingCanvasVisible: true,
            isDrawingOverlayReady: true
        ))
        #expect(!shouldRenderDrawingMapOverlay(
            isDrawingCanvasVisible: false,
            isDrawingOverlayReady: true
        ))
    }

    @Test func offlineSurfaceUsesResolvedOfflineStyleURL() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-1",
                sourceRegionID: "region-1",
                styleURI: "https://example.com/styles/offline.json"
            )
        )
        let offlineEffect = try #require(
            resolveOfflineRegionOpenEffect(
                offlineTarget: target,
                savedCamera: nil
            )
        )
        let input = MapSceneInput(
            selectedTarget: .offline(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: offlineEffect,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)
        )

        let state = MapSceneRenderSurfaceState(input: input)

        #expect(state.mode == .offline)
        #expect(state.styleURLString == "https://example.com/styles/offline.json")
        #expect(state.cameraAction == .none)
        #expect(state.regionOpenToken == "offline:pack-1#1")
        #expect(state.activeRegionBounds == nil)
        #expect(state.offlineRegionDefinition == nil)
        #expect(state.initialCamera == SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0))
    }

    @Test func onlineSurfaceUsesResolvedOnlineStyleURLWhenAvailable() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let effect = OnlineRegionOpenEffectState(
            mapOpenKey: try #require(MapOpenKey(onlineRegionID: "region-1")),
            activeRegionID: "region-1",
            activeRegionName: "Region One",
            bounds: RegionBounds(north: 2, east: 2, south: 1, west: 1),
            setsMapConnected: true,
            styleSelection: ResolvedStyleSelection(
                styleID: "terrain",
                styleURI: "https://example.com/v1/tiles/styles/terrain/style.json"
            ),
            cameraAction: .fitBounds(RegionBounds(north: 2, east: 2, south: 1, west: 1))
        )
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 2,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: effect,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0)
        )

        let state = MapSceneRenderSurfaceState(input: input)

        #expect(state.mode == .online)
        #expect(state.styleURLString == "https://example.com/v1/tiles/styles/terrain/style.json")
        #expect(state.cameraAction == .fitBounds(RegionBounds(north: 2, east: 2, south: 1, west: 1)))
        #expect(state.regionOpenToken == "online:region-1#2")
        #expect(state.activeRegionBounds == RegionBounds(north: 2, east: 2, south: 1, west: 1))
        #expect(state.offlineRegionDefinition == nil)
        #expect(state.initialCamera == SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0))
    }

    @Test func routeStartPointUsesFirstPointAndSupportsSinglePointRoute() {
        let first = RecordedTrackPoint(latitude: -35, longitude: 149, timeEpochMilliseconds: 1_000)
        let second = RecordedTrackPoint(latitude: -34, longitude: 150, timeEpochMilliseconds: 2_000)

        #expect(routeStartPoint(from: []) == nil)
        #expect(routeStartPoint(from: [first]) == first)
        #expect(routeStartPoint(from: [first, second]) == first)
        #expect(routeEndPoint(from: []) == nil)
        #expect(routeEndPoint(from: [first]) == nil)
        #expect(routeEndPoint(from: [first, second]) == second)
    }

    @Test func activeRecordingLineRequiresTwoPoints() {
        let first = RecordedTrackPoint(latitude: -35, longitude: 149, timeEpochMilliseconds: 1_000)
        let second = RecordedTrackPoint(latitude: -34, longitude: 150, timeEpochMilliseconds: 2_000)

        #expect(activeRecordingLinePoints(from: []) == nil)
        #expect(activeRecordingLinePoints(from: [first]) == nil)
        #expect(activeRecordingLinePoints(from: [first, second]) == [first, second])
    }

    @Test func renderSurfaceCarriesDisplayedRouteAndRecordingPoints() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0)
        )
        let displayedRoutePoints = [
            RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1_000),
            RecordedTrackPoint(latitude: 1, longitude: 1, timeEpochMilliseconds: 2_000)
        ]
        let activeRecordingPoints = [
            RecordedTrackPoint(latitude: 2, longitude: 2, timeEpochMilliseconds: 3_000),
            RecordedTrackPoint(latitude: 3, longitude: 3, timeEpochMilliseconds: 4_000)
        ]

        let state = MapSceneRenderSurfaceState(
            input: input,
            displayedRoutePoints: displayedRoutePoints,
            isTrackingDisplayedRoute: true,
            activeRecordingPoints: activeRecordingPoints
        )

        #expect(state.displayedRoutePoints == displayedRoutePoints)
        #expect(state.isTrackingDisplayedRoute)
        #expect(state.activeRecordingPoints == activeRecordingPoints)
    }

    @Test func offlineSurfaceCarriesResolvedOfflineDefinition() throws {
        let target = try #require(
            SelectedOfflineMapTarget(
                offlineRegionID: "pack-2",
                metadataJSON: "{\"bounds\":{\"latN\":2.0,\"lonE\":3.0,\"latS\":1.0,\"lonW\":0.0},\"selected_source_ids\":[\"roads\"]}",
                styleURI: "https://example.com/styles/offline-2.json"
            )
        )
        let offlineEffect = try #require(
            resolveOfflineRegionOpenEffect(
                offlineTarget: target,
                savedCamera: nil
            )
        )
        let input = MapSceneInput(
            selectedTarget: .offline(target),
            regionNavigationNonce: 3,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: offlineEffect,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -34, longitude: 150, zoom: 8, bearing: 0, pitch: 0)
        )

        let state = MapSceneRenderSurfaceState(input: input)

        #expect(state.cameraAction == .fitBounds(RegionBounds(north: 2.0, east: 3.0, south: 1.0, west: 0.0)))
        #expect(state.regionOpenToken == "offline:pack-2#3")
        #expect(state.activeRegionBounds == RegionBounds(north: 2.0, east: 3.0, south: 1.0, west: 0.0))
        #expect(state.offlineRegionDefinition == MapSceneOfflineRegionDefinition(
            styleURI: "https://example.com/styles/offline-2.json",
            bounds: RegionBounds(north: 2.0, east: 3.0, south: 1.0, west: 0.0),
            selectedSourceIDs: ["roads"],
            maximumZoom: 25.5
        ))
    }
}
