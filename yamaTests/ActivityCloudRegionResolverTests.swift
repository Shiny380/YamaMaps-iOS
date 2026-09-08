import Testing
@testable import yama

struct ActivityCloudRegionResolverTests {
    @Test func inferenceCandidatesIncludeLockedProRegions() {
        let proRegion = NavRegion(
            id: "pro-region",
            name: "Pro Region",
            bounds: RegionBounds(north: -35, east: 150, south: -36, west: 149),
            available: true,
            subRegions: [],
            availableStyleIDs: [],
            defaultStyleID: nil,
            info: nil,
            access: .pro
        )

        let candidates = activityRegionInferenceCandidates(regions: [proRegion])

        #expect(candidates == [MapRegionBoundsCandidate(regionID: "pro-region", bounds: proRegion.bounds!)])
        #expect(resolveActivitySummaryRegionID(
            activity: summary(centroid: GeoJSONCoordinate(longitude: 149.2, latitude: -35.3)),
            candidates: candidates
        ) == "pro-region")
    }

    @Test func centroidChoosesSmallestContainingRegionBeforeBbox() {
        let activity = summary(
            bbox: GeoJSONBoundingBox(minLongitude: 149.1, minLatitude: -35.4, maxLongitude: 149.8, maxLatitude: -35.1),
            centroid: GeoJSONCoordinate(longitude: 149.2, latitude: -35.3)
        )

        #expect(resolveActivitySummaryRegionID(
            activity: activity,
            candidates: [
                region("broad", north: -35, east: 150, south: -36, west: 149),
                region("child", north: -35.1, east: 149.5, south: -35.5, west: 149)
            ]
        ) == "child")
    }

    @Test func bboxCenterFallsBackWhenCentroidMissing() {
        let activity = summary(
            bbox: GeoJSONBoundingBox(minLongitude: 149.1, minLatitude: -35.4, maxLongitude: 149.3, maxLatitude: -35.2)
        )

        #expect(resolveActivitySummaryRegionID(
            activity: activity,
            candidates: [region("region-1", north: -35, east: 150, south: -36, west: 149)]
        ) == "region-1")
    }

    @Test func remoteCacheReusesInferenceUntilGeometryOrCandidateContextChanges() {
        let broad = region("broad", north: -35, east: 150, south: -36, west: 149)
        let original = summary(centroid: GeoJSONCoordinate(longitude: 149.2, latitude: -35.3))
        let first = updatedActivityRemoteCache(existing: .empty, activities: [original], candidates: [broad])
        #expect(
            activityInferenceContextKey(candidates: [broad, region("other", north: 1, east: 1, south: 0, west: 0)])
                == activityInferenceContextKey(candidates: [region("other", north: 1, east: 1, south: 0, west: 0), broad])
        )

        let renamed = ActivityCloudSummary(
            activityID: original.activityID,
            name: "Renamed walk",
            version: 2,
            sizeBytes: original.sizeBytes,
            centroid: original.centroid,
            createdAt: original.createdAt,
            updatedAt: "2026-01-02T00:00:00Z"
        )
        let reused = updatedActivityRemoteCache(existing: first, activities: [renamed], candidates: [broad])
        #expect(reused.entries[0].inferredRegionID == "broad")

        let specific = region("specific", north: -35.1, east: 149.5, south: -35.5, west: 149)
        let recomputed = updatedActivityRemoteCache(existing: reused, activities: [renamed], candidates: [broad, specific])
        #expect(recomputed.entries[0].inferredRegionID == "specific")

        let moved = summary(centroid: GeoJSONCoordinate(longitude: 151, latitude: -35.3))
        let geometryChanged = updatedActivityRemoteCache(existing: recomputed, activities: [moved], candidates: [broad, specific])
        #expect(geometryChanged.entries[0].inferredRegionID == nil)
        #expect(updatedActivityRemoteCache(existing: geometryChanged, activities: [], candidates: [broad, specific]).entries.isEmpty)
    }

    @Test func missingCatalogRetainsCachedInferenceForUnchangedGeometry() {
        let activity = summary(centroid: GeoJSONCoordinate(longitude: 149.2, latitude: -35.3))
        let cached = updatedActivityRemoteCache(
            existing: .empty,
            activities: [activity],
            candidates: [region("broad", north: -35, east: 150, south: -36, west: 149)]
        )

        let offline = updatedActivityRemoteCache(existing: cached, activities: [activity], candidates: nil)

        #expect(offline.entries[0].inferredRegionID == "broad")
        #expect(activityInferredRegionIDs(entries: offline.entries) == ["activity-1": "broad"])
    }

    private func summary(
        bbox: GeoJSONBoundingBox? = nil,
        centroid: GeoJSONCoordinate? = nil
    ) -> ActivityCloudSummary {
        ActivityCloudSummary(
            activityID: "activity-1",
            name: "Morning walk",
            version: 1,
            sizeBytes: 10,
            bbox: bbox,
            centroid: centroid,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-01-01T00:00:00Z"
        )
    }

    private func region(
        _ id: String,
        north: Double,
        east: Double,
        south: Double,
        west: Double
    ) -> MapRegionBoundsCandidate {
        MapRegionBoundsCandidate(regionID: id, bounds: RegionBounds(north: north, east: east, south: south, west: west))
    }
}
