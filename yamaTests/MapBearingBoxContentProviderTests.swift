import Foundation
import Testing
@testable import yama

struct MapBearingBoxContentProviderTests {
    @Test func headingFormattingMatchesAndroidCardinalMapping() {
        #expect(MapBearingBoxContentProvider.formatHeadingLine(0) == "N 0.0°")
        #expect(MapBearingBoxContentProvider.formatHeadingLine(11.3) == "NNE 11.3°")
        #expect(MapBearingBoxContentProvider.formatHeadingLine(90) == "E 90.0°")
        #expect(MapBearingBoxContentProvider.formatHeadingLine(225) == "SW 225.0°")
        #expect(MapBearingBoxContentProvider.formatHeadingLine(-10) == "N 350.0°")
    }

    @Test func mapRowUsesBearingBoxCameraAndZoomFormatting() {
        let line = MapBearingBoxContentProvider.formatMapLine(
            SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 9.126,
                bearing: 0,
                pitch: 0
            )
        )

        #expect(line.text == "-36.45605, 148.26368 (9.13)")
        #expect(line.copyText == "-36.45605, 148.26368")
        #expect(MapBearingBoxContentProvider.formatMapLine(nil) == MapBearingBoxLine(text: "--", copyText: nil))
    }

    @Test func locationRowRequiresResolvedProviderLikeAndroid() {
        let validLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            altitudeMeters: 123.44,
            sourceDescription: "Core Location"
        )
        let invalidLocation = MapCurrentLocation(
            latitude: -36.4560494,
            longitude: 148.2636783,
            timestamp: Date(timeIntervalSince1970: 100),
            altitudeMeters: 123.44,
            sourceDescription: nil
        )

        #expect(
            MapBearingBoxContentProvider.formatLocationLine(validLocation) ==
            MapBearingBoxLine(text: "-36.45605, 148.26368", copyText: "-36.45605, 148.26368")
        )
        #expect(MapBearingBoxContentProvider.formatLocationElevationLine(validLocation) == "123.4 m")
        #expect(MapBearingBoxContentProvider.formatLocationLine(invalidLocation) == MapBearingBoxLine(text: "--", copyText: nil))
        #expect(MapBearingBoxContentProvider.formatLocationElevationLine(invalidLocation) == "--")
    }

    @Test func contentBundlesCompassMapAndLocationProviders() {
        let content = MapBearingBoxContentProvider.content(
            bearingBoxState: MapBearingBoxState(
                isExpanded: true,
                compassHeadingDegrees: 270,
                camera: SavedMapCamera(
                    latitude: -36.4560494,
                    longitude: 148.2636783,
                    zoom: 9.126,
                    bearing: 0,
                    pitch: 0
                ),
                mapElevationMeters: 512.34
            ),
            locationState: MapLocationState(
                permission: .authorizedWhenInUse,
                currentLocation: MapCurrentLocation(
                    latitude: -36.5560494,
                    longitude: 148.3636783,
                    timestamp: Date(timeIntervalSince1970: 100),
                    altitudeMeters: 123.44,
                    sourceDescription: "Core Location"
                )
            )
        )

        #expect(content.headingLine == "W 270.0°")
        #expect(content.mapLine.text == "-36.45605, 148.26368 (9.13)")
        #expect(content.mapElevationLine == "512.3 m")
        #expect(content.locationLine.text == "-36.55605, 148.36368")
        #expect(content.locationElevationLine == "123.4 m")
    }

    @Test func demQueryRequestIsOnlyPreparedWhenExpandedCameraAndSourceExist() {
        let expandedState = MapBearingBoxState(
            isExpanded: true,
            camera: SavedMapCamera(
                latitude: -36.4560494,
                longitude: 148.2636783,
                zoom: 9,
                bearing: 0,
                pitch: 0
            )
        )
        let collapsedState = MapBearingBoxState(isExpanded: false, camera: expandedState.camera)

        #expect(
            MapBearingBoxContentProvider.pendingDEMQueryRequest(
                bearingBoxState: expandedState,
                rasterDEMSourceID: "dem-source"
            ) == MapBearingBoxDEMQueryRequest(
                sourceID: "dem-source",
                latitude: -36.4560494,
                longitude: 148.2636783
            )
        )
        #expect(MapBearingBoxContentProvider.pendingDEMQueryRequest(bearingBoxState: collapsedState, rasterDEMSourceID: "dem-source") == nil)
        #expect(MapBearingBoxContentProvider.pendingDEMQueryRequest(bearingBoxState: expandedState, rasterDEMSourceID: nil) == nil)
        #expect(MapBearingBoxContentProvider.pendingDEMQueryRequest(bearingBoxState: MapBearingBoxState(isExpanded: true), rasterDEMSourceID: "dem-source") == nil)
    }

    @Test func placeholderDemServiceReturnsNilUntilQueryingIsImplemented() async {
        let service = PlaceholderMapBearingBoxDEMQueryService()
        let elevation = await service.elevationMeters(
            for: MapBearingBoxDEMQueryRequest(
                sourceID: "dem-source",
                latitude: -36.4560494,
                longitude: 148.2636783
            )
        )

        #expect(elevation == nil)
    }
}
