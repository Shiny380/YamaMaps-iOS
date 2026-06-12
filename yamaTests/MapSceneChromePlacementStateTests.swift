import CoreGraphics
import Testing
@testable import yama

@MainActor
struct MapSceneChromePlacementStateTests {
    @Test func selectedTargetShowsBearingBoxAndBottomRightActionAreaByDefault() throws {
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
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: "Region One")

        let state = MapSceneChromePlacementState(input: input, containerState: containerState)

        #expect(state.showsBearingBox)
        #expect(state.showsActionArea)
        #expect(state.showsConnectionBanner == false)
        #expect(state.actionDockSide == .bottomRight)
        #expect(state.topChromePadding > 0)
    }

    @Test func createRegionModeHidesActionAreaWhileKeepingBearingBox() throws {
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
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(activityState: .createRegion)
        )
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: "Region One")

        let state = MapSceneChromePlacementState(input: input, containerState: containerState)

        #expect(state.showsBearingBox)
        #expect(!state.showsActionArea)
    }

    @Test func connectionBannerPushesTopChromeDownAndDockSideCanFlip() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 1,
            baseMapStyles: [],
            hasServerConnectionIssue: true,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(actionDockSide: .bottomLeft)
        )
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: "Region One")
        let baselineInput = MapSceneInput(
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
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(actionDockSide: .bottomLeft)
        )
        let baselineContainerState = MapSceneContainerState(input: baselineInput, selectedOnlineRegionName: "Region One")

        let state = MapSceneChromePlacementState(input: input, containerState: containerState)
        let baselineState = MapSceneChromePlacementState(input: baselineInput, containerState: baselineContainerState)

        #expect(state.showsConnectionBanner)
        #expect(state.actionDockSide == .bottomLeft)
        #expect(state.topChromePadding > baselineState.topChromePadding)
    }
}
