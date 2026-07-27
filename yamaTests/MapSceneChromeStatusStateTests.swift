import Testing
@testable import yama

@MainActor
struct MapSceneChromeStatusStateTests {
    @Test func statusStateShowsRecordingAndFreehandChipsFromInput() {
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
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            isRecordingStarted: true,
            isRecordingPaused: true,
            isFreehandActive: true
        )

        let state = MapSceneChromeStatusState(input: input)

        #expect(state.showsRecordingChip)
        #expect(state.isRecordingPaused)
        #expect(state.showsFreehandChip)
    }

    @Test func statusStateHidesChipsWhenInactive() {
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

        let state = MapSceneChromeStatusState(input: input)

        #expect(!state.showsRecordingChip)
        #expect(!state.isRecordingPaused)
        #expect(!state.showsFreehandChip)
    }

    @Test func statusStateCoexistsWithVisibleChromeInputs() throws {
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
            initialCamera: SavedMapCamera(latitude: -36, longitude: 148, zoom: 9, bearing: 0, pitch: 0),
            uiState: MapSceneUIState(actionDockSide: .bottomLeft),
            isRecordingStarted: true,
            isRecordingPaused: false,
            isFreehandActive: true
        )

        let state = MapSceneChromeStatusState(input: input)

        #expect(state.showsRecordingChip)
        #expect(!state.isRecordingPaused)
        #expect(state.showsFreehandChip)
    }
}
