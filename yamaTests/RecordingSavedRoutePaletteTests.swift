import Foundation
import Testing
@testable import yama

struct RecordingSavedRoutePaletteTests {
    @Test func savedRoutePaletteOnlyShowsForDefaultCollapsedDockWithDisplayedRoute() {
        let displayed = makeDisplayedSavedRecording(startTrackingOnDisplay: false, pointCount: 3)

        #expect(shouldShowSavedRoutePalette(activityState: .default, isActionDockExpanded: false, displayedSavedRoute: displayed))
        #expect(shouldShowSavedRoutePalette(activityState: .record, isActionDockExpanded: false, displayedSavedRoute: displayed) == false)
        #expect(shouldShowSavedRoutePalette(activityState: .default, isActionDockExpanded: true, displayedSavedRoute: displayed) == false)
        #expect(shouldShowSavedRoutePalette(activityState: .default, isActionDockExpanded: false, displayedSavedRoute: nil) == false)
    }

    @Test func displayedSavedRouteTrackingRequiresNonTrackingRouteWithAtLeastTwoPoints() {
        #expect(canTrackDisplayedSavedRoute(makeDisplayedSavedRecording(startTrackingOnDisplay: false, pointCount: 3)))
        #expect(canTrackDisplayedSavedRoute(makeDisplayedSavedRecording(startTrackingOnDisplay: true, pointCount: 3)) == false)
        #expect(canTrackDisplayedSavedRoute(makeDisplayedSavedRecording(startTrackingOnDisplay: false, pointCount: 1)) == false)
        #expect(canTrackDisplayedSavedRoute(nil) == false)
    }
}

private func makeDisplayedSavedRecording(startTrackingOnDisplay: Bool, pointCount: Int) -> DisplayedSavedRecording {
    let points = (0..<pointCount).map {
        RecordedTrackPoint(latitude: Double($0), longitude: Double($0), timeEpochMilliseconds: Int64($0 + 1))
    }
    let recording = SavedRouteRecording(
        id: "recording-1",
        name: "Morning route",
        savedAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 1,
        backingFileURL: URL(fileURLWithPath: "/tmp/route.gpx"),
        regionMetadata: RecordingRegionMetadata(regionID: "region-1", regionName: "Region", regionSlug: "region", source: "online")
    )
    return DisplayedSavedRecording(
        recording: recording,
        payload: RouteDisplayPayload(
            recordingID: recording.id,
            regionID: recording.regionMetadata.regionID,
            name: recording.name,
            pointCount: pointCount,
            startTrackingOnDisplay: startTrackingOnDisplay
        ),
        recordedDurationMilliseconds: 1_000,
        stats: calculateRecordedRouteStats(points: points, recordedDurationMilliseconds: 1_000),
        points: points
    )
}
