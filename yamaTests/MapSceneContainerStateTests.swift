import Testing
@testable import yama

@MainActor
struct MapSceneContainerStateTests {
    @Test func noSelectionShowsEmptyStateWithoutBanner() {
        let input = MapSceneInput(
            selectedTarget: nil,
            regionNavigationNonce: 0,
            baseMapStyles: [],
            hasServerConnectionIssue: true,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(),
            pendingLibraryOpenRequest: nil,
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0)
        )

        let state = MapSceneContainerState(input: input, selectedOnlineRegionName: nil)

        #expect(state.modeLabel == "Online")
        #expect(state.activityLabel == "Default")
        #expect(state.selectedTargetSummary == "None")
        #expect(state.showsEmptySelectionState)
        #expect(state.showsConnectionBanner == false)
    }

    @Test func onlineSelectionShowsBannerAndUsesRegionName() throws {
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))
        let route = RouteDisplayPayload(
            recordingID: "rec-1",
            regionID: "region-1",
            name: "Morning Route",
            pointCount: 4
        )
        let input = MapSceneInput(
            selectedTarget: .online(target),
            regionNavigationNonce: 2,
            baseMapStyles: [],
            hasServerConnectionIssue: true,
            onlineRegionOpenEffect: nil,
            offlineRegionOpenEffect: nil,
            routeDisplay: MapRouteDisplayState(displayedRoute: route),
            pendingLibraryOpenRequest: .recording(
                LibraryRecordingOpenPayload(
                    requestToken: 2,
                    route: route
                )
            ),
            pendingExternalOpenRequest: nil,
            resolvedOpenAction: nil,
            initialCamera: SavedMapCamera(latitude: -35, longitude: 149, zoom: 7, bearing: 0, pitch: 0)
        )

        let state = MapSceneContainerState(input: input, selectedOnlineRegionName: "Region One")

        #expect(state.modeLabel == "Online")
        #expect(state.activityLabel == "Default")
        #expect(state.regionLabel == "Region One")
        #expect(state.routeLabel == "Morning Route")
        #expect(state.pendingLibraryLabel == "Recording · Morning Route")
        #expect(state.showsConnectionBanner)
        #expect(state.showsEmptySelectionState == false)
    }
}
