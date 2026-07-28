import Testing
@testable import yama

@MainActor
struct DrawingHitTestingTests {
    @Test func nearestDrawingBodyHitReturnsNearestDrawing() {
        let drawingA = ProjectedDrawing(
            drawing: MapDrawing(
                id: "1",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 10, y: 0)]
        )
        let drawingB = ProjectedDrawing(
            drawing: MapDrawing(
                id: "2",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 20), ScreenPoint(x: 10, y: 20)]
        )

        let hit = DrawingHitTesting.nearestDrawingBodyHit(
            tap: ScreenPoint(x: 6, y: 2),
            drawings: [drawingA, drawingB]
        )

        #expect(hit?.target == .drawingBody(drawingID: "1"))
    }

    @Test func nearestDrawingBodyHitReturnsInteriorHitForClosedShape() {
        let rectangle = ProjectedDrawing(
            drawing: MapDrawing(
                id: "9",
                featureType: .rectangle,
                points: [
                    GeoPoint(latitude: 0, longitude: 0),
                    GeoPoint(latitude: 0, longitude: 1),
                    GeoPoint(latitude: 1, longitude: 1),
                    GeoPoint(latitude: 1, longitude: 0)
                ]
            ),
            points: [
                ScreenPoint(x: 0, y: 0),
                ScreenPoint(x: 10, y: 0),
                ScreenPoint(x: 10, y: 10),
                ScreenPoint(x: 0, y: 10)
            ]
        )

        let hit = DrawingHitTesting.nearestDrawingBodyHit(
            tap: ScreenPoint(x: 5, y: 5),
            drawings: [rectangle]
        )

        #expect(hit?.target == .drawingBody(drawingID: "9"))
        #expect(hit?.distancePixels == 0)
    }

    @Test func nearestHandleHitPrefersClosestParametricHandle() {
        let hit = DrawingHitTesting.nearestHandleHit(
            tap: ScreenPoint(x: 12, y: 12),
            handles: [
                ProjectedHandle(target: .ellipseCenter(drawingID: "5"), point: ScreenPoint(x: 10, y: 10)),
                ProjectedHandle(target: .ellipseAxisHandle(drawingID: "5", axis: .east), point: ScreenPoint(x: 50, y: 10))
            ]
        )

        #expect(hit?.target == .ellipseCenter(drawingID: "5"))
    }

    @Test func nearestHandleHitSupportsRotateHandleTargets() {
        let hit = DrawingHitTesting.nearestHandleHit(
            tap: ScreenPoint(x: 42, y: 6),
            handles: [
                ProjectedHandle(target: .ellipseAxisHandle(drawingID: "8", axis: .north), point: ScreenPoint(x: 10, y: 10)),
                ProjectedHandle(target: .shapeRotateHandle(drawingID: "8"), point: ScreenPoint(x: 40, y: 8))
            ]
        )

        #expect(hit?.target == .shapeRotateHandle(drawingID: "8"))
    }

    @Test func preferredHitTargetPrioritizesEndpointsThenVerticesThenSegmentsThenBody() {
        let drawing = ProjectedDrawing(
            drawing: MapDrawing(
                id: "line-1",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 20, y: 0)]
        )

        let hit = DrawingHitTesting.resolvePreferredHitTarget(
            tap: ScreenPoint(x: 1, y: 0),
            drawing: drawing,
            visibleHandleTargets: [ProjectedHandle(target: .endpoint(drawingID: "line-1", endpointIndex: 0), point: ScreenPoint(x: 0, y: 0))]
        )

        #expect(hit?.target == .endpoint(drawingID: "line-1", endpointIndex: 0))
    }

    @Test func locationPuckHitReturnsNilWhenOutsideThreshold() {
        let hit = DrawingHitTesting.locationPuckHit(
            tap: ScreenPoint(x: 100, y: 100),
            puck: ScreenPoint(x: 150, y: 150),
            hitRadiusPixels: 20
        )

        #expect(hit == nil)
    }

    @Test func endpointHitRadiusScalesFromAndroidPixelsToIOSPoints() {
        let drawing = ProjectedDrawing(
            drawing: MapDrawing(
                id: "line-1",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 100, y: 0)]
        )

        #expect(DrawingHitTesting.nearestEndpointHit(
            tap: ScreenPoint(x: 12, y: 0),
            drawing: drawing,
            screenScale: 2
        )?.target == .endpoint(drawingID: "line-1", endpointIndex: 0))

        #expect(DrawingHitTesting.nearestEndpointHit(
            tap: ScreenPoint(x: 12, y: 0),
            drawing: drawing,
            screenScale: 3
        ) == nil)
    }

    @Test func segmentHitUsesTighterScaledRadius() {
        let drawing = ProjectedDrawing(
            drawing: MapDrawing(
                id: "line-2",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 100, y: 0)]
        )

        #expect(DrawingHitTesting.nearestSegmentHit(
            tap: ScreenPoint(x: 50, y: 7),
            drawing: drawing,
            screenScale: 3
        ) == nil)
    }

    @Test func poiBodyHitUsesTighterScaledRadius() {
        let poi = ProjectedDrawing(
            drawing: MapDrawing(
                id: "poi-2",
                featureType: .poi,
                points: [GeoPoint(latitude: 0, longitude: 0)]
            ),
            points: [ScreenPoint(x: 40, y: 30)]
        )

        #expect(DrawingHitTesting.nearestDrawingBodyHit(
            tap: ScreenPoint(x: 51, y: 30),
            drawings: [poi],
            screenScale: 3
        ) == nil)
    }

    @Test func preferredDrawingBodyHitMatchesAndroidPriorityOrdering() {
        let line = ProjectedDrawing(
            drawing: MapDrawing(
                id: "line-1",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 40, y: 0)]
        )
        let poi = ProjectedDrawing(
            drawing: MapDrawing(
                id: "poi-1",
                featureType: .poi,
                points: [GeoPoint(latitude: 0, longitude: 0)]
            ),
            points: [ScreenPoint(x: 20, y: 10)]
        )

        let hit = DrawingHitTesting.preferredDrawingBodyHit(
            tap: ScreenPoint(x: 20, y: 4),
            drawings: [line, poi]
        )

        #expect(hit?.target == .drawingBody(drawingID: "poi-1"))
    }

    @Test func preferredBrowseHitTargetLetsPoiBeatOverlappingLineSegments() {
        let line = ProjectedDrawing(
            drawing: MapDrawing(
                id: "line-1",
                featureType: .line,
                points: [GeoPoint(latitude: 0, longitude: 0), GeoPoint(latitude: 0, longitude: 1)]
            ),
            points: [ScreenPoint(x: 0, y: 0), ScreenPoint(x: 40, y: 0)]
        )
        let poi = ProjectedDrawing(
            drawing: MapDrawing(
                id: "poi-1",
                featureType: .poi,
                points: [GeoPoint(latitude: 0, longitude: 0)]
            ),
            points: [ScreenPoint(x: 20, y: 8)]
        )

        let hit = DrawingHitTesting.resolvePreferredBrowseHitTarget(
            tap: ScreenPoint(x: 20, y: 4),
            drawings: [line, poi]
        )

        #expect(hit?.target == .drawingBody(drawingID: "poi-1"))
    }
}
