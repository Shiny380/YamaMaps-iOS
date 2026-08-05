import Testing
@testable import yama

struct MapRegionTargetResolverTests {
    @Test func keepsExactRegionBeforeUsingBoundsFallback() {
        let regionID = resolvePlanRegionID(
            exactRegionID: "old-region",
            points: [GeoPoint(latitude: -35.1, longitude: 149.1)],
            candidates: [region("new-region", north: -35, east: 150, south: -36, west: 149)]
        )

        #expect(regionID == "old-region")
    }

    @Test func resolverSnapshotCanonicalizesExactRegionID() {
        let resolver = PlanRegionResolver(
            exactRegionIDs: ["region-1": "region-1"],
            candidates: []
        )

        #expect(resolver.resolve(storedRegionID: " region-1 ", drawings: []) == "region-1")
    }

    @Test func resolverSnapshotFallsBackForMissingExactRegion() {
        let resolver = PlanRegionResolver(
            exactRegionIDs: [:],
            candidates: [region("region-2", north: -35, east: 150, south: -36, west: 149)]
        )

        #expect(resolver.resolve(
            storedRegionID: "old-region",
            drawings: [MapDrawing(
                id: "drawing-1",
                featureType: .poi,
                points: [GeoPoint(latitude: -35.1, longitude: 149.1)],
                color: .red,
                info: CanvasInfo(title: "", notes: "")
            )]
        ) == "region-2")
    }

    @Test func resolvesOnlyContainingRegion() {
        let regionID = resolvePlanRegionID(
            exactRegionID: nil,
            points: [
                GeoPoint(latitude: -35.1, longitude: 149.1),
                GeoPoint(latitude: -35.2, longitude: 149.2)
            ],
            candidates: [
                region("region-1", north: -35, east: 150, south: -36, west: 149),
                region("region-2", north: -34, east: 148, south: -37, west: 147)
            ]
        )

        #expect(regionID == "region-1")
    }

    @Test func resolvesAcrossAntiMeridianBounds() {
        let regionID = resolvePlanRegionID(
            exactRegionID: nil,
            points: [
                GeoPoint(latitude: 1, longitude: 175),
                GeoPoint(latitude: -1, longitude: -175)
            ],
            candidates: [region("wrapped", north: 10, east: -170, south: -10, west: 170)]
        )

        #expect(regionID == "wrapped")
    }

    @Test func resolvesMostSpecificContainingRegion() {
        let regionID = resolvePlanRegionID(
            exactRegionID: nil,
            points: [GeoPoint(latitude: -35.1, longitude: 149.1)],
            candidates: [
                region("parent", north: -34, east: 150, south: -36, west: 148),
                region("child", north: -35, east: 149.5, south: -35.5, west: 149)
            ]
        )

        #expect(regionID == "child")
    }

    @Test func rejectsAmbiguousEmptyInvalidAndOutOfBoundsPlans() {
        let bounds = RegionBounds(north: 2, east: 2, south: 0, west: 0)
        let candidates = [
            MapRegionBoundsCandidate(regionID: "one", bounds: bounds),
            MapRegionBoundsCandidate(regionID: "two", bounds: bounds)
        ]

        #expect(resolvePlanRegionID(
            exactRegionID: nil,
            points: [GeoPoint(latitude: 1, longitude: 1)],
            candidates: candidates
        ) == nil)
        #expect(resolvePlanRegionID(exactRegionID: nil, points: [], candidates: candidates) == nil)
        #expect(resolvePlanRegionID(
            exactRegionID: nil,
            points: [GeoPoint(latitude: 3, longitude: 1)],
            candidates: [region("region", north: 2, east: 2, south: 0, west: 0)]
        ) == nil)
        #expect(resolvePlanRegionID(
            exactRegionID: nil,
            points: [GeoPoint(latitude: 1, longitude: 1)],
            candidates: [region("invalid", north: 0, east: 0, south: 2, west: 2)]
        ) == nil)
    }

    private func region(
        _ id: String,
        north: Double,
        east: Double,
        south: Double,
        west: Double
    ) -> MapRegionBoundsCandidate {
        MapRegionBoundsCandidate(
            regionID: id,
            bounds: RegionBounds(north: north, east: east, south: south, west: west)
        )
    }
}
