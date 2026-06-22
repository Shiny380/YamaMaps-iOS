import Testing
@testable import yama

@MainActor
struct DrawingShapeEditingSupportTests {
    @Test func initialShapeRotationDegreesUsesNegativeMapBearing() {
        #expect(DrawingShapeEditingSupport.initialShapeRotationDegrees(mapBearingDegrees: 30) == 330)
        #expect(DrawingShapeEditingSupport.initialShapeRotationDegrees(mapBearingDegrees: -45) == 45)
    }

    @Test func rectangleAndEllipseMeasurementsUseCanonicalGeometry() {
        let rectangle = MapDrawing(
            id: "rect-1",
            featureType: .rectangle,
            geometry: .rectangle(
                RectangleGeometry(
                    center: GeoPoint(latitude: -35.75, longitude: 148.25),
                    halfWidthMeters: 250,
                    halfHeightMeters: 125,
                    rotationDegrees: 42
                )
            )
        )
        let ellipse = MapDrawing(
            id: "ellipse-1",
            featureType: .ellipse,
            geometry: .ellipse(
                EllipseGeometry(
                    center: GeoPoint(latitude: -35.75, longitude: 148.25),
                    radiusXMeters: 250,
                    radiusYMeters: 250,
                    rotationDegrees: 18
                )
            )
        )

        #expect(rectangle.measurements.perimeterMeters == 1500)
        #expect(abs((ellipse.measurements.perimeterMeters ?? 0) - (2 * Double.pi * 250)) < 0.001)
    }

    @Test func poiMeasurementIsEmpty() {
        let drawing = MapDrawing(
            id: "poi-1",
            featureType: .poi,
            geometry: .singlePoint(GeoPoint(latitude: -35.75, longitude: 148.25))
        )

        #expect(drawing.measurements.lineDistanceMeters == nil)
        #expect(drawing.measurements.perimeterMeters == nil)
    }

    @Test func parametricEditHandlesMatchAndroidTaxonomy() {
        let rectangle = MapDrawing(
            id: "rect-1",
            featureType: .rectangle,
            geometry: .rectangle(
                RectangleGeometry(
                    center: GeoPoint(latitude: -35.75, longitude: 148.25),
                    halfWidthMeters: 250,
                    halfHeightMeters: 125,
                    rotationDegrees: 0
                )
            )
        )
        let ellipse = MapDrawing(
            id: "ellipse-1",
            featureType: .ellipse,
            geometry: .ellipse(
                EllipseGeometry(
                    center: GeoPoint(latitude: -35.75, longitude: 148.25),
                    radiusXMeters: 250,
                    radiusYMeters: 125,
                    rotationDegrees: 0
                )
            )
        )

        #expect(rectangle.parametricEditHandles().map(\.target) == [
            .rectangleCorner(drawingID: "rect-1", corner: .southWest),
            .rectangleCorner(drawingID: "rect-1", corner: .southEast),
            .rectangleCorner(drawingID: "rect-1", corner: .northEast),
            .rectangleCorner(drawingID: "rect-1", corner: .northWest),
            .shapeRotateHandle(drawingID: "rect-1")
        ])
        #expect(ellipse.parametricEditHandles().map(\.target) == [
            .ellipseCenter(drawingID: "ellipse-1"),
            .ellipseAxisHandle(drawingID: "ellipse-1", axis: .north),
            .ellipseAxisHandle(drawingID: "ellipse-1", axis: .south),
            .ellipseAxisHandle(drawingID: "ellipse-1", axis: .east),
            .ellipseAxisHandle(drawingID: "ellipse-1", axis: .west),
            .shapeRotateHandle(drawingID: "ellipse-1")
        ])
    }

    @Test func editTransactionDefersMeasurementRefreshUntilEnd() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.line)
        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0))
        canvas.appendPoint(GeoPoint(latitude: -36.0, longitude: 148.001))
        canvas.finishStroke()

        let drawingID = try! #require(canvas.drawings.first?.id)
        let originalDistance = try! #require(canvas.drawings.first?.measurements.lineDistanceMeters)

        canvas.beginEditTransaction(target: .vertex(drawingID: drawingID, vertexIndex: 1))
        canvas.updateDrawingVertex(
            drawingID: drawingID,
            vertexIndex: 1,
            newPoint: GeoPoint(latitude: -36.0, longitude: 148.01)
        )

        let duringEditDistance = try! #require(canvas.drawings.first?.measurements.lineDistanceMeters)
        #expect(duringEditDistance == originalDistance)

        canvas.endEditTransaction()

        let refreshedDistance = try! #require(canvas.drawings.first?.measurements.lineDistanceMeters)
        #expect(refreshedDistance > originalDistance)
    }
}
