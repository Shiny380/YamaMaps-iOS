import Foundation
import Testing
@testable import yama

struct RecordingSavedRoutePaletteTests {
    @Test func savedRoutePaletteOnlyShowsForDefaultCollapsedDockWithDisplayedRoute() {
        let displayed = makeDisplayedSavedRecording(startTrackingAfterDisplay: false, pointCount: 3)

        #expect(shouldShowSavedRoutePalette(activityState: .default, isActionDockExpanded: false, displayedSavedRoute: displayed))
        #expect(shouldShowSavedRoutePalette(activityState: .record, isActionDockExpanded: false, displayedSavedRoute: displayed) == false)
        #expect(shouldShowSavedRoutePalette(activityState: .default, isActionDockExpanded: true, displayedSavedRoute: displayed) == false)
        #expect(shouldShowSavedRoutePalette(activityState: .default, isActionDockExpanded: false, displayedSavedRoute: nil) == false)
    }

    @Test func displayedSavedRouteTrackingRequiresAtLeastTwoPoints() {
        #expect(canTrackDisplayedSavedRoute(makeDisplayedSavedRecording(startTrackingAfterDisplay: false, pointCount: 3)))
        #expect(canTrackDisplayedSavedRoute(makeDisplayedSavedRecording(startTrackingAfterDisplay: true, pointCount: 3)))
        #expect(canTrackDisplayedSavedRoute(makeDisplayedSavedRecording(startTrackingAfterDisplay: false, pointCount: 1)) == false)
        #expect(canTrackDisplayedSavedRoute(nil) == false)
    }

    @Test func savedRouteTrackingStateUsesTrackedTarget() {
        let displayed = makeDisplayedSavedRecording(startTrackingAfterDisplay: false, pointCount: 3)

        #expect(isTrackingSavedRoute(
            recordingID: displayed.recording.id,
            trackedLineTarget: .savedRoute(
                recordingID: displayed.recording.id,
                routeRegionID: "region-1",
                points: displayed.points.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude) }
            )
        ))
    }
}

private func makeDisplayedSavedRecording(startTrackingAfterDisplay: Bool, pointCount: Int) -> DisplayedSavedRecording {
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
            startTrackingAfterDisplay: startTrackingAfterDisplay
        ),
        recordedDurationMilliseconds: 1_000,
        stats: calculateRecordedRouteStats(points: points, recordedDurationMilliseconds: 1_000),
        points: points
    )
}
