import Foundation
import Testing
@testable import yama

@MainActor
struct MapBearingBoxPresentationStateTests {
    @Test func collapsedStateUsesDrawFallbackCanvasName() throws {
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
            uiState: MapSceneUIState(activityState: .draw),
            bearingBoxState: MapBearingBoxState(compassHeadingDegrees: 33),
            currentCanvasName: nil,
            lineTrackingDisplay: "start: 1, end: 2, total: 3"
        )

        let state = MapBearingBoxPresentationState(input: input)

        #expect(state.headingLine == "NNE    |    33°")
        #expect(state.currentCanvasName == "New / unsaved canvas")
        #expect(state.lineTrackingDisplay == "start: 1, end: 2, total: 3")
        #expect(state.isExpanded == false)
    }

    @Test func expandedStateUsesProviderFormattedRows() throws {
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
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: MapCurrentLocation(
                    latitude: -35.22222,
                    longitude: 149.11111,
                    timestamp: .distantPast,
                    altitudeMeters: 611.4,
                    sourceDescription: "gps"
                )
            ),
            bearingBoxState: MapBearingBoxState(
                isExpanded: true,
                compassHeadingDegrees: 90,
                camera: SavedMapCamera(latitude: -35.12345, longitude: 149.54321, zoom: 12.345, bearing: 0, pitch: 0),
                mapElevationMeters: 701.2
            )
        )

        let state = MapBearingBoxPresentationState(input: input)

        #expect(state.isExpanded)
        #expect(state.mapLine.text == "-35.12345, 149.54321 (12.35)")
        #expect(state.mapElevationLine == "701.2 m")
        #expect(state.locationLine.text == "-35.22222, 149.11111")
        #expect(state.locationElevationLine == "611.4 m")
    }
}
