import Foundation
import Testing
@testable import yama

@MainActor
struct DrawingCanvasStateTests {
    private let coordinateTolerance = 1e-9
    private let geometryToleranceMeters = 1e-6

    private func linePoint(_ index: Int) -> GeoPoint {
        GeoPoint(
            latitude: -36.0 + (Double(index) * 0.001),
            longitude: 148.0 + (Double(index) * 0.001)
        )
    }

    private func snapAnchor(point: GeoPoint? = nil) -> PathSnapAnchor {
        let resolvedPoint = point ?? linePoint(1)
        return PathSnapAnchor(
            featureReference: SnapFeatureReference(
                sourceID: "source",
                sourceLayerID: "layer",
                featureID: "feature",
                coordinateHash: nil,
                stableID: "source|layer|feature"
            ),
            layerID: "roads",
            sourceGeometry: [linePoint(0), resolvedPoint],
            snappedPoint: resolvedPoint,
            segmentIndex: 0,
            segmentT: 1.0,
            distanceAlongLineMeters: segmentDistanceMeters(linePoint(0), resolvedPoint),
            tapDistancePixels: 4.0
        )
    }

    private func expectPoint(_ actual: GeoPoint, equals expected: GeoPoint) {
        #expect(abs(actual.latitude - expected.latitude) < coordinateTolerance)
        #expect(abs(actual.longitude - expected.longitude) < coordinateTolerance)
    }

    @Test func defaultModeIsHand() {
        let canvas = DrawingCanvasState()
        #expect(canvas.selectedTool == .hand)
    }

    @Test func deleteSelectedDrawingRemovesOnlySelectionAndSupportsUndo() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.line)
        canvas.startStroke(point: linePoint(0))
        canvas.appendPoint(linePoint(1))
        canvas.finishStroke()
        let selectedDrawingID = try! #require(canvas.drawings.first?.id)

        canvas.setTool(.poi)
        canvas.startStroke(point: linePoint(2))
        canvas.finishStroke()
        let remainingDrawingID = try! #require(canvas.drawings.last?.id)

        canvas.selectDrawing(selectedDrawingID)
        canvas.deleteSelectedDrawing()

        #expect(canvas.drawings.map(\.id) == [remainingDrawingID])
        #expect(canvas.selectedDrawingID == nil)

        canvas.undo()

        #expect(canvas.drawings.map(\.id) == [selectedDrawingID, remainingDrawingID])
        #expect(canvas.selectedDrawingID == nil)

        canvas.deleteSelectedDrawing()
        #expect(canvas.drawings.map(\.id) == [selectedDrawingID, remainingDrawingID])
    }

    @Test func appendPointIgnoresNearbyPoints() {
        let canvas = DrawingCanvasState()

        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0))
        canvas.appendPoint(GeoPoint(latitude: -36.0, longitude: 148.0))
        canvas.appendPoint(GeoPoint(latitude: -36.0, longitude: 148.000001))

        #expect(canvas.activeStroke.count == 1)
    }

    @Test func appendPointsAppendsChunkAndRecordsSingleUndoStep() {
        let canvas = DrawingCanvasState()
        let start = linePoint(0)
        let first = linePoint(1)
        let nearFirst = GeoPoint(latitude: first.latitude, longitude: first.longitude + 0.000001)
        let second = linePoint(2)

        canvas.setTool(.line)
        canvas.startStroke(point: start)
        canvas.appendPoints([first, nearFirst, second])

        #expect(canvas.activeStroke == [start, first, second])

        canvas.undo()
        #expect(canvas.activeStroke == [start])

        canvas.undo()
        #expect(canvas.activeStroke.isEmpty)
    }

    @Test func pathSnapAnchorClearsOnCancelFinishModeSwitchAndUndo() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.line)
        canvas.startStroke(point: linePoint(0))
        canvas.updatePathSnapAnchor(snapAnchor())
        canvas.cancelActiveStroke()
        #expect(canvas.lastPathSnapAnchor == nil)

        canvas.startStroke(point: linePoint(0))
        canvas.appendPoint(linePoint(1))
        canvas.updatePathSnapAnchor(snapAnchor(point: linePoint(1)))
        canvas.finishStroke()
        #expect(canvas.lastPathSnapAnchor == nil)

        canvas.startStroke(point: linePoint(0))
        canvas.updatePathSnapAnchor(snapAnchor())
        canvas.setTool(.polygon)
        #expect(canvas.lastPathSnapAnchor == nil)

        canvas.startStroke(point: linePoint(0))
        canvas.updatePathSnapAnchor(snapAnchor())
        canvas.undo()
        #expect(canvas.activeStroke.isEmpty)
        #expect(canvas.lastPathSnapAnchor == nil)
    }

    @Test func finishStrokeAddsLineWhenStrokeHasTwoPoints() {
        let canvas = DrawingCanvasState()
        let start = GeoPoint(latitude: -36.0, longitude: 148.0)
        let end = GeoPoint(latitude: -36.0, longitude: 148.001)

        canvas.setTool(.line)
        canvas.startStroke(point: start)
        canvas.appendPoint(end)
        canvas.finishStroke()

        let drawing = try! #require(canvas.drawings.first)
        #expect(canvas.drawings.count == 1)
        #expect(drawing.featureType == .line)
        #expect(abs((drawing.measurements.lineDistanceMeters ?? 0) - segmentDistanceMeters(start, end)) < geometryToleranceMeters)
        #expect(canvas.activeStroke.isEmpty)
        #expect(canvas.canUndo)
        #expect(canvas.canRedo == false)
    }

    @Test func poiPlacementReturnsToHandAndSelectsNewDrawing() {
        let canvas = DrawingCanvasState()
        let point = GeoPoint(latitude: -36.0, longitude: 148.0)

        canvas.setTool(.poi)
        canvas.setColor(.green)
        canvas.startStroke(point: point)

        let drawing = try! #require(canvas.drawings.first)
        #expect(canvas.selectedTool == .hand)
        #expect(canvas.selectedDrawingID == drawing.id)
        #expect(drawing.featureType == .poi)
        #expect(drawing.color == .green)
        #expect(drawing.geometry == .singlePoint(point))
        #expect(canvas.activeStroke.isEmpty)
    }

    @Test func updatePOIElevationUpdatesOnlyTargetPOI() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.poi)
        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0))
        let poiID = try! #require(canvas.drawings.first?.id)

        canvas.setTool(.line)
        canvas.startStroke(point: linePoint(0))
        canvas.appendPoint(linePoint(1))
        canvas.finishStroke()
        let lineID = try! #require(canvas.drawings.last?.id)

        canvas.updatePOIElevation(drawingID: poiID, elevationMeters: 123.4)

        #expect(abs((canvas.drawings.first(where: { $0.id == poiID })?.measurements.poiElevationMeters ?? 0) - 123.4) < geometryToleranceMeters)
        #expect(canvas.drawings.first(where: { $0.id == lineID })?.measurements.poiElevationMeters == nil)
    }

    @Test func rectangleModeCommitsCanonicalGeometry() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.rectangle)
        canvas.startStroke(
            point: GeoPoint(latitude: -36.0, longitude: 148.0),
            rotationDegrees: 45.0
        )
        canvas.updateDragPoint(GeoPoint(latitude: -35.5, longitude: 148.5))
        let preview = canvas.activePreviewPoints()
        canvas.finishStroke()

        let drawing = try! #require(canvas.drawings.first)
        let geometry = try! #require(drawing.geometry.rectangle)
        #expect(drawing.featureType == .rectangle)
        #expect(drawing.points.count == 4)
        #expect(abs(geometry.rotationDegrees - 45.0) < coordinateTolerance)
        #expect(drawing.points == preview)
    }

    @Test func ellipseModeCommitsCanonicalGeometry() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.ellipse)
        canvas.startStroke(
            point: GeoPoint(latitude: -36.0, longitude: 148.0),
            rotationDegrees: 30.0
        )
        canvas.updateDragPoint(GeoPoint(latitude: -35.5, longitude: 148.5))
        let preview = canvas.activePreviewPoints()
        canvas.finishStroke()

        let drawing = try! #require(canvas.drawings.first)
        let geometry = try! #require(drawing.geometry.ellipse)
        #expect(drawing.featureType == .ellipse)
        #expect(drawing.points.count >= 24)
        #expect(abs(geometry.rotationDegrees - 30.0) < coordinateTolerance)
        #expect(drawing.points == preview)
    }

    @Test func rectangleCornerEditPreservesRotationAndUndo() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.rectangle)
        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0), rotationDegrees: 45.0)
        canvas.updateDragPoint(GeoPoint(latitude: -35.5, longitude: 148.5))
        canvas.finishStroke()

        let drawingID = try! #require(canvas.drawings.first?.id)
        let original = try! #require(canvas.drawings.first?.geometry.rectangle)
        let northEast = original.point(for: .northEast)

        canvas.updateRectangleCorner(
            drawingID: drawingID,
            corner: .northEast,
            newPoint: GeoPoint(
                latitude: northEast.latitude + (northEast.latitude - original.center.latitude),
                longitude: northEast.longitude + (northEast.longitude - original.center.longitude)
            )
        )

        let rectangle = try! #require(canvas.drawings.first?.geometry.rectangle)
        #expect(abs(rectangle.rotationDegrees - 45.0) < coordinateTolerance)
        #expect(rectangle.halfWidthMeters > original.halfWidthMeters)
        #expect(rectangle.halfHeightMeters > original.halfHeightMeters)

        canvas.undo()
        let restored = try! #require(canvas.drawings.first?.geometry.rectangle)
        #expect(abs(restored.rotationDegrees - original.rotationDegrees) < coordinateTolerance)
        #expect(abs(restored.halfWidthMeters - original.halfWidthMeters) < geometryToleranceMeters)
        #expect(abs(restored.halfHeightMeters - original.halfHeightMeters) < geometryToleranceMeters)
    }

    @Test func ellipseAxisAndTranslationUpdatesCanonicalGeometry() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.ellipse)
        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0), rotationDegrees: 30.0)
        canvas.updateDragPoint(GeoPoint(latitude: -35.5, longitude: 148.5))
        canvas.finishStroke()

        let drawingID = try! #require(canvas.drawings.first?.id)
        let original = try! #require(canvas.drawings.first?.geometry.ellipse)
        let eastHandle = original.point(for: .east)

        canvas.updateEllipseAxisHandle(
            drawingID: drawingID,
            axis: .east,
            newPoint: GeoPoint(
                latitude: eastHandle.latitude + (eastHandle.latitude - original.center.latitude),
                longitude: eastHandle.longitude + (eastHandle.longitude - original.center.longitude)
            )
        )
        canvas.translateDrawing(
            drawingID: drawingID,
            target: .ellipseCenter(drawingID: drawingID),
            deltaLatitude: 0.1,
            deltaLongitude: -0.2
        )

        let ellipse = try! #require(canvas.drawings.first?.geometry.ellipse)
        #expect(abs(ellipse.center.latitude - (-35.65)) < coordinateTolerance)
        #expect(abs(ellipse.center.longitude - 148.05) < coordinateTolerance)
        #expect(abs(ellipse.rotationDegrees - 30.0) < coordinateTolerance)
        #expect(ellipse.radiusXMeters > original.radiusXMeters)
        #expect(abs(ellipse.radiusYMeters - original.radiusYMeters) < geometryToleranceMeters)

        canvas.undo()
        canvas.undo()

        let restored = try! #require(canvas.drawings.first?.geometry.ellipse)
        #expect(abs(restored.center.latitude - (-35.75)) < coordinateTolerance)
        #expect(abs(restored.center.longitude - 148.25) < coordinateTolerance)
        #expect(abs(restored.rotationDegrees - original.rotationDegrees) < coordinateTolerance)
        #expect(abs(restored.radiusXMeters - original.radiusXMeters) < geometryToleranceMeters)
        #expect(abs(restored.radiusYMeters - original.radiusYMeters) < geometryToleranceMeters)
    }

    @Test func updateShapeRotationRotatesRectangleAndSupportsUndo() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.rectangle)
        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0), rotationDegrees: 0.0)
        canvas.updateDragPoint(GeoPoint(latitude: -35.5, longitude: 148.5))
        canvas.finishStroke()

        let drawingID = try! #require(canvas.drawings.first?.id)
        let original = try! #require(canvas.drawings.first?.geometry.rectangle)
        let eastPoint = GeoPoint(
            latitude: original.center.latitude,
            longitude: original.point(for: .southEast).longitude
        )

        canvas.updateShapeRotation(drawingID: drawingID, newHandlePoint: eastPoint)

        let rotated = try! #require(canvas.drawings.first?.geometry.rectangle)
        #expect(abs(rotated.rotationDegrees - 270.0) < coordinateTolerance)
        #expect(rotated.center == original.center)
        #expect(abs(rotated.halfWidthMeters - original.halfWidthMeters) < geometryToleranceMeters)
        #expect(abs(rotated.halfHeightMeters - original.halfHeightMeters) < geometryToleranceMeters)

        canvas.undo()

        let restored = try! #require(canvas.drawings.first?.geometry.rectangle)
        #expect(abs(restored.rotationDegrees - original.rotationDegrees) < coordinateTolerance)
        #expect(abs(restored.halfWidthMeters - original.halfWidthMeters) < geometryToleranceMeters)
        #expect(abs(restored.halfHeightMeters - original.halfHeightMeters) < geometryToleranceMeters)
    }

    @Test func updateShapeRotationRotatesEllipseAndSupportsUndo() {
        let canvas = DrawingCanvasState()

        canvas.setTool(.ellipse)
        canvas.startStroke(point: GeoPoint(latitude: -36.0, longitude: 148.0), rotationDegrees: 0.0)
        canvas.updateDragPoint(GeoPoint(latitude: -35.5, longitude: 148.5))
        canvas.finishStroke()

        let drawingID = try! #require(canvas.drawings.first?.id)
        let original = try! #require(canvas.drawings.first?.geometry.ellipse)

        canvas.updateShapeRotation(
            drawingID: drawingID,
            newHandlePoint: original.point(for: .east)
        )

        let rotated = try! #require(canvas.drawings.first?.geometry.ellipse)
        #expect(abs(rotated.rotationDegrees - 270.0) < coordinateTolerance)
        #expect(rotated.center == original.center)
        #expect(abs(rotated.radiusXMeters - original.radiusXMeters) < geometryToleranceMeters)
        #expect(abs(rotated.radiusYMeters - original.radiusYMeters) < geometryToleranceMeters)

        canvas.undo()

        let restored = try! #require(canvas.drawings.first?.geometry.ellipse)
        #expect(abs(restored.rotationDegrees - original.rotationDegrees) < coordinateTolerance)
        #expect(abs(restored.radiusXMeters - original.radiusXMeters) < geometryToleranceMeters)
        #expect(abs(restored.radiusYMeters - original.radiusYMeters) < geometryToleranceMeters)
    }

    @Test func beginContinuationFromLineStartReversesAndRewritesOriginalDrawing() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.line)
        canvas.startStroke(point: linePoint(0))
        canvas.appendPoint(linePoint(1))
        canvas.appendPoint(linePoint(2))
        canvas.finishStroke()

        let drawingID = try! #require(canvas.drawings.first?.id)
        canvas.selectDrawing(drawingID, target: .endpoint(drawingID: drawingID, endpointIndex: 0))

        #expect(canvas.beginContinuation(target: .endpoint(drawingID: drawingID, endpointIndex: 0)))
        #expect(canvas.selectedTool == .line)
        #expect(canvas.activeStroke == [linePoint(2), linePoint(1), linePoint(0)])

        canvas.appendPoint(linePoint(3))
        canvas.finishStroke()

        #expect(canvas.drawings.count == 1)
        let updated = try! #require(canvas.drawings.first)
        #expect(updated.id == drawingID)
        #expect(updated.pointListGeometry == [linePoint(2), linePoint(1), linePoint(0), linePoint(3)])
        #expect(canvas.selectedDrawingID == drawingID)
        #expect(canvas.selectedTool == .hand)
    }

    @Test func loadCanvasRestoresHistoryButClearsSelectionAndActiveStroke() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.line)
        canvas.startStroke(point: linePoint(0))
        canvas.appendPoint(linePoint(1))
        canvas.finishStroke()
        let drawing = try! #require(canvas.drawings.first)
        let history = canvas.snapshotHistory()

        let restored = DrawingCanvasState()
        restored.loadCanvas(savedDrawings: [drawing], historySnapshot: history, selectedTool: .line)

        #expect(restored.drawings == [drawing])
        #expect(restored.selectedDrawingID == nil)
        #expect(restored.activeStroke.isEmpty)
        #expect(restored.canUndo)
        #expect(restored.selectedTool == .line)
    }

    @Test func geometryRoundTripsCanonicalShapesThroughJSON() throws {
        let drawings = [
            MapDrawing(
                id: "1",
                featureType: .poi,
                geometry: .singlePoint(GeoPoint(latitude: -35.7, longitude: 148.3))
            ),
            MapDrawing(
                id: "2",
                featureType: .rectangle,
                geometry: .rectangle(
                    RectangleGeometry(
                        center: GeoPoint(latitude: -35.75, longitude: 148.25),
                        halfWidthMeters: 250,
                        halfHeightMeters: 125,
                        rotationDegrees: 42
                    )
                )
            ),
            MapDrawing(
                id: "3",
                featureType: .ellipse,
                geometry: .ellipse(
                    EllipseGeometry(
                        center: GeoPoint(latitude: -35.75, longitude: 148.25),
                        radiusXMeters: 400,
                        radiusYMeters: 250,
                        rotationDegrees: 18
                    )
                )
            )
        ]

        let data = try JSONEncoder().encode(drawings)
        let restored = try JSONDecoder().decode([MapDrawing].self, from: data)

        #expect(restored == drawings)
        #expect(restored[0].geometry == drawings[0].geometry)
        #expect(restored[1].geometry == drawings[1].geometry)
        #expect(restored[2].geometry == drawings[2].geometry)
    }
}
