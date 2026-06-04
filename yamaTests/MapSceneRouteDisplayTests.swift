import Testing
@testable import yama

@MainActor
struct MapSceneRouteDisplayTests {
    @Test func pendingOnlineRouteDisplaysWhenCanonicalRegionMatches() throws {
        let payload = RouteDisplayPayload(
            recordingID: "rec-1",
            regionID: "region-1",
            name: "Morning Route",
            pointCount: 12
        )
        let request = PendingRouteDisplayRequest.awaitRecordingRegion(
            payload: payload,
            targetRegionID: "region-1"
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-1"))

        let resolved = resolveDisplayedRoute(
            from: request,
            selectedTarget: .online(target)
        )

        #expect(resolved == payload)
    }

    @Test func pendingOfflineRouteDisplaysWhenOfflinePackMatches() throws {
        let payload = RouteDisplayPayload(
            recordingID: "rec-2",
            regionID: "region-1",
            name: "Offline Route",
            pointCount: 20
        )
        let request = PendingRouteDisplayRequest.awaitOfflineRegion(
            payload: payload,
            originOfflineRegionID: "pack-1",
            targetOfflineRegionID: "pack-2"
        )
        let target = try #require(SelectedOfflineMapTarget(
            offlineRegionID: "pack-2",
            sourceRegionID: "region-1"
        ))

        let resolved = resolveDisplayedRoute(
            from: request,
            selectedTarget: .offline(target)
        )

        #expect(resolved == payload)
    }

    @Test func pendingRouteDoesNotDisplayForWrongTarget() throws {
        let payload = RouteDisplayPayload(
            recordingID: "rec-3",
            regionID: "region-1",
            name: "Wrong Target Route",
            pointCount: 5
        )
        let request = PendingRouteDisplayRequest.awaitRecordingRegion(
            payload: payload,
            targetRegionID: "region-1"
        )
        let target = try #require(SelectedOnlineMapTarget(regionID: "region-2"))

        let resolved = resolveDisplayedRoute(
            from: request,
            selectedTarget: .online(target)
        )

        #expect(resolved == nil)
    }
}
