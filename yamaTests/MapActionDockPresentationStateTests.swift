import Testing
@testable import yama

@MainActor
struct MapActionDockPresentationStateTests {
    @Test func expandedDockUsesAndroidSectionsAndEnablement() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 0,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(actionDockSide: .bottomLeft),
            isActionDockExpanded: true
        )

        let state = MapActionDockPresentationState(input: input)

        #expect(state.isExpanded)
        #expect(state.side == .bottomLeft)
        #expect(state.menuItems.map(\.title) == ["Main menu", "Plans", "Activities"])
        #expect(state.menuItems.map(\.action) == [.mainMenu, .plans, .recordings])
        #expect(state.toolItems.map(\.title) == ["Record", "Plan", "Collab Plan", "Download region"])
        #expect(state.toolItems.map(\.action) == [.record, .plan, .collabPlan, .downloadRegion])
        #expect(state.menuItems.map(\.isEnabled) == [true, true, true])
        #expect(state.toolItems.map(\.isEnabled) == [true, true, true, true])
    }

    @Test func collapsedDockKeepsExactUtilityOrderAndFollowVisualState() {
        let route = RouteDisplayPayload(recordingID: "rec-1", regionID: "region-1", name: "Morning", pointCount: 3)
        let input = MapSceneInput(
            selectedTarget: nil,
            regionNavigationNonce: 0,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(displayedRoute: route),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(isDrawingCanvasVisible: false, isDisplayedRouteVisible: true),
            locationState: MapLocationState(permission: .authorizedWhenInUse, followMode: .trackingCompass),
            isLineTrackingActive: true
        )

        let state = MapActionDockPresentationState(input: input)

        #expect(state.isExpanded == false)
        #expect(state.utilityKinds == [.stopLineTracking, .overlayVisibility, .layers, .location])
        #expect(state.overlayVisible)
        #expect(state.followMode == .trackingCompass)
        #expect(state.menuItems[1].isEnabled == false)
        #expect(state.toolItems[0].isEnabled == false)
        #expect(state.toolItems[3].isEnabled == false)
    }

    @Test func collapsedDockHonorsOverlayAndLineTrackingOverrides() {
        let route = RouteDisplayPayload(recordingID: "rec-1", regionID: "region-1", name: "Morning", pointCount: 3)
        let input = MapSceneInput(
            selectedTarget: nil,
            regionNavigationNonce: 0,
            baseMapStyles: [],
            hasServerConnectionIssue: false,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(displayedRoute: route),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(isDrawingCanvasVisible: false, isDisplayedRouteVisible: true),
            isLineTrackingActive: false
        )

        let state = MapActionDockPresentationState(
            input: input,
            overlayVisibleOverride: false,
            lineTrackingActiveOverride: true
        )

        #expect(state.overlayVisible == false)
        #expect(state.utilityKinds == [.stopLineTracking, .overlayVisibility, .layers, .location])
    }

    @Test func collapsedDockOmitsStopTrackingWhenInactive() {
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
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)
        )

        let state = MapActionDockPresentationState(input: input)

        #expect(state.utilityKinds == [.overlayVisibility, .layers, .location])
    }

    @Test func resolveNextOverlayVisibilityMatchesAndroidCombinedOverlayRules() {
        #expect(resolveNextOverlayVisibility(
            isDrawingCanvasVisible: true,
            hasDisplayedRoute: false,
            isDisplayedRouteVisible: false
        ) == false)
        #expect(resolveNextOverlayVisibility(
            isDrawingCanvasVisible: false,
            hasDisplayedRoute: true,
            isDisplayedRouteVisible: true
        ) == false)
        #expect(resolveNextOverlayVisibility(
            isDrawingCanvasVisible: false,
            hasDisplayedRoute: true,
            isDisplayedRouteVisible: false
        ) == true)
        #expect(resolveNextOverlayVisibility(
            isDrawingCanvasVisible: false,
            hasDisplayedRoute: false,
            isDisplayedRouteVisible: false
        ) == true)
    }
}
