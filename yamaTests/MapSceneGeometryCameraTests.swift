import Testing
@testable import yama

struct MapSceneGeometryCameraTests {
    @Test func resolveGeometryCameraTargetReturnsNilForEmptyPoints() {
        #expect(resolveGeometryCameraTarget(points: []) == nil)
    }

    @Test func resolveGeometryCameraTargetReturnsFocusPointWithoutBoundsForSinglePoint() {
        let target = resolveGeometryCameraTarget(
            points: [GeoPoint(latitude: -35, longitude: 149)]
        )

        #expect(target?.focusPoint == GeoPoint(latitude: -35, longitude: 149))
        #expect(target?.bounds == nil)
        #expect(target?.shouldFitBounds == false)
    }

    @Test func resolveGeometryCameraTargetReturnsBoundsForDistinctPoints() {
        let target = resolveGeometryCameraTarget(
            points: [
                GeoPoint(latitude: -35, longitude: 149),
                GeoPoint(latitude: -35.2, longitude: 149.3)
            ]
        )

        #expect(target?.focusPoint == GeoPoint(latitude: -35, longitude: 149))
        #expect(target?.bounds == RegionBounds(north: -35, east: 149.3, south: -35.2, west: 149))
        #expect(target?.shouldFitBounds == true)
    }

    @Test func resolveGeometryCameraTargetDoesNotFitDegenerateBounds() {
        let target = resolveGeometryCameraTarget(
            points: [
                GeoPoint(latitude: -35, longitude: 149),
                GeoPoint(latitude: -35, longitude: 149)
            ]
        )

        #expect(target?.bounds == RegionBounds(north: -35, east: 149, south: -35, west: 149))
        #expect(target?.shouldFitBounds == false)
    }
}
