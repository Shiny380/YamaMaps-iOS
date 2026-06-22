import Testing
@testable import yama

@MainActor
struct DrawingMapOverlayTests {
    @Test func handModeMissPassesThroughWithoutSelection() {
        let canvas = DrawingCanvasState()

        #expect(resolveActionDown(for: canvas, touch: ScreenPoint(x: 300, y: 300)).shouldHandleInOverlay == false)
    }

    @Test func handModeMissStaysInOverlayWhenSelectionExists() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [lineDrawing(id: "line")])
        canvas.selectDrawing("line")

        #expect(resolveActionDown(for: canvas, touch: ScreenPoint(x: 300, y: 300)).shouldHandleInOverlay == true)
    }

    @Test func selectedLineEndpointResolvesAsEndpointDragTarget() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [lineDrawing(id: "line")])
        canvas.selectDrawing("line")

        let resolution = resolveActionDown(for: canvas, touch: ScreenPoint(x: 0, y: 0))

        #expect(resolution.selectedDrawingDraggableTarget == .drawingHandle(.endpoint(drawingID: "line", endpointIndex: 0)))
        #expect(resolution.shouldHandleInOverlay == true)
    }

    @Test func selectedPoiUsesBodyHitForDrag() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [poiDrawing(id: "poi")])
        canvas.selectDrawing("poi")

        let resolution = resolveActionDown(for: canvas, touch: ScreenPoint(x: 20, y: 20))

        #expect(resolution.selectedDrawingDraggableTarget == .drawingHandle(.drawingBody(drawingID: "poi")))
        #expect(resolution.shouldHandleInOverlay == true)
    }

    @Test func selectedPoiHasNoVertexHandleTarget() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [poiDrawing(id: "poi")])
        canvas.selectDrawing("poi")

        let resolution = resolveActionDown(for: canvas, touch: ScreenPoint(x: 20, y: 20))

        #expect(resolution.selectedDrawingDraggableTarget != .drawingHandle(.vertex(drawingID: "poi", vertexIndex: 0)))
        #expect(resolution.selectedDrawingDraggableTarget != .drawingHandle(.endpoint(drawingID: "poi", endpointIndex: 0)))
    }

    @Test func activeStrokeEndpointResolvesAsContinuationTarget() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.line)
        canvas.startStroke(point: point(0, 0))
        canvas.appendPoint(point(0, 100))

        let resolution = resolveActionDown(for: canvas, touch: ScreenPoint(x: 0, y: 0))

        #expect(resolution.activeStrokeDraggableTarget == .activeStrokeEndpoint(.start))
    }

    @Test func lineContinuationDragAppendsToActiveStroke() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [lineDrawing(id: "line")])
        canvas.selectDrawing("line")
        #expect(canvas.beginContinuation(target: .endpoint(drawingID: "line", endpointIndex: 1)))

        let result = updateDrawingForHandleDrag(
            canvasState: canvas,
            target: .drawingHandle(.endpoint(drawingID: "line", endpointIndex: 1)),
            newPoint: point(0, 200),
            previousPoint: point(0, 100),
            historyRecorded: false,
            continuationActivated: true
        )

        #expect(canvas.activeStroke.count == 3)
        #expect(canvas.activeStroke.last == point(0, 200))
        #expect(result.previousPoint == point(0, 200))
    }

    @Test func closedShapesUseAndroidParityFillOpacity() {
        #expect(drawingFillOpacity(for: .polygon) == 0.4)
        #expect(drawingFillOpacity(for: .rectangle) == 0.4)
        #expect(drawingFillOpacity(for: .ellipse) == 0.4)
        #expect(drawingFillOpacity(for: .line) == 0)
        #expect(drawingFillOpacity(for: .poi) == 0)
    }

    @Test func nonClosedShapesDoNotUseShapeFillOpacity() {
        #expect(drawingFillOpacity(for: .line) == 0)
        #expect(drawingFillOpacity(for: .poi) == 0)
    }

    private func resolveActionDown(
        for canvas: DrawingCanvasState,
        touch: ScreenPoint
    ) -> DrawingActionDownResolution {
        resolveDrawingActionDown(
            canvasState: canvas,
            touch: touch,
            viewport: viewport,
            projector: projector
        )
    }

    private func lineDrawing(id: String) -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: .line,
            points: [point(0, 0), point(0, 100)]
        )
    }

    private func poiDrawing(id: String) -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: .poi,
            points: [point(20, 20)]
        )
    }

    private func point(_ latitude: Double, _ longitude: Double) -> GeoPoint {
        GeoPoint(latitude: latitude, longitude: longitude)
    }

    private var projector: (GeoPoint) -> ScreenPoint? {
        { point in
            ScreenPoint(x: point.longitude, y: point.latitude)
        }
    }

    private var viewport: HandleViewport {
        HandleViewport(minX: -50, minY: -50, maxX: 500, maxY: 500, marginPixels: 24)
    }
}
