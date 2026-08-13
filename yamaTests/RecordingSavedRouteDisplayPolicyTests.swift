import Foundation
import Testing
@testable import yama

struct RecordingSavedRouteDisplayPolicyTests {
    @Test func savedRecordingDisplayShowsNowForOnlineMode() {
        let decision = resolveSavedRecordingDisplayDecision(
            savedRecording: savedRecording(regionID: "region-1"),
            loadedRoute: RecordedRoute(
                name: "Loaded Route",
                exportedAtEpochMilliseconds: 1,
                recordedDurationMilliseconds: 30_000,
                points: routePoints
            ),
            loadedPoints: routePoints,
            state: SavedRouteDisplaySelectionState(mapMode: .online),
            startTrackingAfterDisplay: true
        )

        guard case let .showNow(payload) = decision else {
            Issue.record("Expected showNow")
            return
        }
        #expect(payload.recordingID == "route-1")
        #expect(payload.regionID == "region-1")
        #expect(payload.name == "Loaded Route")
        #expect(payload.startTrackingAfterDisplay)
    }

    @Test func resolveOfflineSavedRouteOpenReturnsCurrentRegionWhenBoundsMatch() {
        let resolved = resolveOfflineSavedRouteOpen(
            routePoints: routePoints,
            currentOfflineRegionID: "pack-1",
            currentOfflineRegionBounds: RegionBounds(north: 1, east: 1, south: -1, west: -1),
            currentSourceRegionID: "region-1",
            offlineRegions: [
                OfflineSavedRouteCandidate(
                    offlineRegionID: "pack-1",
                    bounds: RegionBounds(north: 1, east: 1, south: -1, west: -1),
                    sourceRegionID: "region-1"
                )
            ]
        )

        #expect(resolved?.openInCurrentRegion == true)
        #expect(resolved?.targetOfflineRegionID == "pack-1")
    }

    @Test func savedRecordingDisplayOfflineFallbackDefersSiblingPackOpen() {
        let decision = resolveSavedRecordingDisplayDecision(
            savedRecording: savedRecording(regionID: "region-1"),
            loadedRoute: RecordedRoute(
                name: "Loaded Route",
                exportedAtEpochMilliseconds: 1,
                recordedDurationMilliseconds: 30_000,
                points: routePoints
            ),
            loadedPoints: routePoints,
            state: SavedRouteDisplaySelectionState(
                mapMode: .offline,
                currentOfflineRegionID: "pack-1",
                currentOfflineRegionBounds: RegionBounds(north: 10, east: 10, south: 9, west: 9),
                currentOfflineSourceRegionID: "region-1",
                offlineRouteCandidates: [
                    OfflineSavedRouteCandidate(
                        offlineRegionID: "pack-2",
                        bounds: RegionBounds(north: 1, east: 1, south: -1, west: -1),
                        sourceRegionID: "region-1"
                    )
                ]
            ),
            startTrackingAfterDisplay: true
        )

        guard case let .defer(request) = decision else {
            Issue.record("Expected deferred offline request")
            return
        }
        guard case let .awaitOfflineRegion(payload, originOfflineRegionID, targetOfflineRegionID) = request else {
            Issue.record("Expected awaitOfflineRegion request")
            return
        }
        #expect(originOfflineRegionID == "pack-1")
        #expect(targetOfflineRegionID == "pack-2")
        #expect(payload.startTrackingAfterDisplay)
    }

    @Test func resolveOfflineSavedRouteOpenReturnsNilWhenCanonicalSourceMissing() {
        let resolved = resolveOfflineSavedRouteOpen(
            routePoints: routePoints,
            currentOfflineRegionID: "pack-1",
            currentOfflineRegionBounds: RegionBounds(north: 10, east: 10, south: 9, west: 9),
            currentSourceRegionID: nil,
            offlineRegions: [
                OfflineSavedRouteCandidate(
                    offlineRegionID: "pack-2",
                    bounds: RegionBounds(north: 1, east: 1, south: -1, west: -1),
                    sourceRegionID: "region-1"
                )
            ]
        )

        #expect(resolved == nil)
    }

    @Test func savedRecordingDisplayOfflineErrorWhenNoSiblingContainsRoute() {
        let decision = resolveSavedRecordingDisplayDecision(
            savedRecording: savedRecording(regionID: "region-1"),
            loadedRoute: nil,
            loadedPoints: routePoints,
            state: SavedRouteDisplaySelectionState(
                mapMode: .offline,
                currentOfflineRegionID: "pack-1",
                currentOfflineRegionBounds: RegionBounds(north: 10, east: 10, south: 9, west: 9),
                currentOfflineSourceRegionID: "region-1",
                offlineRouteCandidates: []
            ),
            startTrackingAfterDisplay: false
        )

        #expect(decision == .showError("No offline region for route"))
    }

    @Test func applyingUpdatedRecordingInfoIgnoresDifferentDisplayedRoute() {
        let displayed = RouteDisplayPayload(
            recordingID: "other-route",
            regionID: "region-1",
            name: "Old Route",
            pointCount: 2,
            startTrackingAfterDisplay: true
        )
        let updated = applyUpdatedRecordingInfoToDisplayedRoute(
            displayedRoute: displayed,
            originalRecordingID: "route-1",
            updatedRecording: SavedRouteRecording(
                id: "route-1-renamed",
                name: "Summit Push",
                savedAtEpochMilliseconds: 1,
                updatedAtEpochMilliseconds: 2,
                backingFileURL: URL(fileURLWithPath: "/tmp/route-1-renamed.gpx"),
                regionMetadata: RecordingRegionMetadata(regionID: "region-9", regionName: "Region 9", regionSlug: "region-9", source: "online"),
                notes: "Water near creek"
            )
        )

        #expect(updated == displayed)
    }

    @Test func applyingUpdatedRecordingInfoUpdatesMatchingDisplayedRoute() {
        let displayed = RouteDisplayPayload(
            recordingID: "route-1",
            regionID: "region-1",
            name: "Old Route",
            pointCount: 2,
            startTrackingAfterDisplay: true
        )
        let updated = applyUpdatedRecordingInfoToDisplayedRoute(
            displayedRoute: displayed,
            originalRecordingID: "route-1",
            updatedRecording: SavedRouteRecording(
                id: "route-1-renamed",
                name: "Summit Push",
                savedAtEpochMilliseconds: 1,
                updatedAtEpochMilliseconds: 2,
                backingFileURL: URL(fileURLWithPath: "/tmp/route-1-renamed.gpx"),
                regionMetadata: RecordingRegionMetadata(regionID: "region-9", regionName: "Region 9", regionSlug: "region-9", source: "online"),
                notes: "Water near creek"
            )
        )

        #expect(updated?.recordingID == "route-1-renamed")
        #expect(updated?.regionID == "region-9")
        #expect(updated?.name == "Summit Push")
        #expect(updated?.pointCount == 2)
        #expect(updated?.startTrackingAfterDisplay == true)
    }
}

private let routePoints: [RecordedTrackPoint] = [
    RecordedTrackPoint(latitude: 0, longitude: 0, timeEpochMilliseconds: 1),
    RecordedTrackPoint(latitude: 0.5, longitude: 0.5, timeEpochMilliseconds: 2)
]

private func savedRecording(regionID: String) -> SavedRouteRecording {
    SavedRouteRecording(
        id: "route-1",
        name: "Saved Route",
        savedAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 1,
        backingFileURL: URL(fileURLWithPath: "/tmp/route-1.gpx"),
        regionMetadata: RecordingRegionMetadata(regionID: regionID, regionName: "Region", regionSlug: regionID, source: "online"),
        notes: "Stored notes"
    )
}
