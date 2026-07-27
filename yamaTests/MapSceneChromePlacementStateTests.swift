import CoreGraphics
import SwiftUI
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
        #expect(state.topChromePadding == MapChromeLayout.topChromePadding)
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
        #expect(baselineState.topChromePadding == MapChromeLayout.topChromePadding)
        #expect(state.topChromePadding == MapChromeLayout.topChromePaddingWithBanner)
    }

    @Test func noSelectedTargetHidesBearingBoxAndActionArea() {
        let input = MapSceneInput(
            selectedTarget: nil,
            regionNavigationNonce: 0,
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
        let containerState = MapSceneContainerState(input: input, selectedOnlineRegionName: nil)

        let state = MapSceneChromePlacementState(input: input, containerState: containerState)

        #expect(!state.showsBearingBox)
        #expect(!state.showsActionArea)
        #expect(state.topChromePadding == MapChromeLayout.topChromePadding)
    }

    @Test func dockSideHelpersPreserveLeftRightAlignmentParity() {
        #expect(MapActionDockSide.bottomLeft.actionAreaAlignment == .bottomLeading)
        #expect(MapActionDockSide.bottomLeft.horizontalAlignment == .leading)
        #expect(MapActionDockSide.bottomRight.actionAreaAlignment == .bottomTrailing)
        #expect(MapActionDockSide.bottomRight.horizontalAlignment == .trailing)
    }
}
