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

    @Test func polygonActiveStrokeVertexTouchDoesNotBeginTapGesture() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.polygon)
        canvas.startStroke(point: point(0, 0))
        canvas.appendPoint(point(100, 0))
        canvas.appendPoint(point(100, 100))

        let resolution = resolveActionDown(for: canvas, touch: ScreenPoint(x: 0, y: 0))

        #expect(resolution.activeStrokeDraggableTarget == .activeStrokeVertex(0))
        #expect(!shouldBeginDrawTapGesture(selectedTool: .polygon, resolution: resolution, hasSelection: false))
    }

    @Test func polygonBlankTouchStillBeginsTapGestureToAddPoint() {
        let canvas = DrawingCanvasState()
        canvas.setTool(.polygon)
        canvas.startStroke(point: point(0, 0))
        canvas.appendPoint(point(100, 0))
        canvas.appendPoint(point(100, 100))

        let resolution = resolveActionDown(for: canvas, touch: ScreenPoint(x: 300, y: 300))

        #expect(resolution.activeStrokeDraggableTarget == nil)
        #expect(shouldBeginDrawTapGesture(selectedTool: .polygon, resolution: resolution, hasSelection: false))
    }

    @Test func rectangleTapSelectsCompletedDrawing() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [polygonDrawing(id: "poly")])
        canvas.setTool(.rectangle)

        let didSelect = trySelectCompletedDrawingAtTap(
            canvasState: canvas,
            touch: ScreenPoint(x: 50, y: 50),
            viewport: viewport,
            projector: projector
        )

        #expect(didSelect)
        #expect(canvas.selectedDrawingID == "poly")
        #expect(canvas.selectedTool == .hand)
    }

    @Test func activeStrokeTapDoesNotSelectCompletedDrawing() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [polygonDrawing(id: "poly")])
        canvas.setTool(.polygon)
        canvas.startStroke(point: point(200, 200))
        canvas.appendPoint(point(220, 220))
        canvas.appendPoint(point(240, 240))

        let didSelect = trySelectCompletedDrawingAtTap(
            canvasState: canvas,
            touch: ScreenPoint(x: 50, y: 50),
            viewport: viewport,
            projector: projector
        )

        #expect(!didSelect)
        #expect(canvas.selectedDrawingID == nil)
        #expect(canvas.selectedTool == .polygon)
        #expect(canvas.activeStroke.count == 3)
    }

    @Test func browseTapSelectsDrawingWithoutStartingContinuation() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [lineDrawing(id: "line")])

        let result = handleBrowseDrawingTap(
            canvasState: canvas,
            touch: ScreenPoint(x: 0, y: 0),
            projector: projector
        )

        #expect(result == .hit)
        #expect(canvas.selectedDrawingID == "line")
        #expect(canvas.activeStroke.isEmpty)
        #expect(canvas.continuedDrawingSession == nil)
    }

    @Test func browseTapMissClearsExistingSelection() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [lineDrawing(id: "line")])
        canvas.selectDrawing("line")

        let result = handleBrowseDrawingTap(
            canvasState: canvas,
            touch: ScreenPoint(x: 300, y: 300),
            projector: projector
        )

        #expect(result == .deselectedMiss)
        #expect(canvas.selectedDrawingID == nil)
    }

    @Test func browseTapMissWithoutSelectionReturnsMiss() {
        let canvas = DrawingCanvasState()
        canvas.loadCanvas(savedDrawings: [lineDrawing(id: "line")])

        let result = handleBrowseDrawingTap(
            canvasState: canvas,
            touch: ScreenPoint(x: 300, y: 300),
            projector: projector
        )

        #expect(result == .miss)
        #expect(canvas.selectedDrawingID == nil)
    }

    @Test func drawingOverlayBucketsSeparateClosedShapeFillsFromLineAndPoiPasses() {
        let buckets = buildDrawingOverlaySavedDrawingBuckets(
            drawings: [polygonDrawing(id: "poly"), lineDrawing(id: "line"), poiDrawing(id: "poi")],
            selectedDrawingID: nil,
            trackedLineDrawingID: nil,
            continuedDrawingID: nil
        )

        #expect(buckets.unselectedClosedShapeFillIDs == ["poly"])
        #expect(buckets.unselectedStrokeIDs == ["poly", "line"])
        #expect(buckets.unselectedPoiIDs == ["poi"])
    }

    @Test func drawingOverlayBucketsExcludeSelectedTrackedAndContinuedFromUnselectedPasses() {
        let buckets = buildDrawingOverlaySavedDrawingBuckets(
            drawings: [polygonDrawing(id: "poly"), lineDrawing(id: "tracked"), poiDrawing(id: "poi")],
            selectedDrawingID: "poi",
            trackedLineDrawingID: "tracked",
            continuedDrawingID: "poly"
        )

        #expect(buckets.unselectedClosedShapeFillIDs.isEmpty)
        #expect(buckets.unselectedStrokeIDs.isEmpty)
        #expect(buckets.unselectedPoiIDs.isEmpty)
        #expect(buckets.selectedDrawingID == "poi")
        #expect(buckets.trackedLineDrawingID == "tracked")
    }

    @Test func drawingAndTrackingStyleConstantsMatchAndroidParity() {
        #expect(DrawingOverlayStyleConstants.activeDrawingLineWidth == 3.0)
        #expect(DrawingOverlayStyleConstants.drawingLineWidth == 2.0)
        #expect(DrawingOverlayStyleConstants.activeEraserLineWidth == 9.0)
        #expect(DrawingOverlayStyleConstants.selectionHaloWidth == 7.0)
        #expect(DrawingOverlayStyleConstants.rotateConnectorWidth == 2.0)
        #expect(DrawingOverlayStyleConstants.closedDrawingFillOpacity == 0.2)
        #expect(LineTrackingVisualStyle.haloRed == 52.0 / 255.0)
        #expect(LineTrackingVisualStyle.haloGreen == 199.0 / 255.0)
        #expect(LineTrackingVisualStyle.haloBlue == 89.0 / 255.0)
        #expect(LineTrackingVisualStyle.haloWidth == 10.0)
        #expect(DrawingOverlayStyleConstants.activeStartPointColor == "#30D158")
        #expect(DrawingOverlayStyleConstants.activeLatestPointColor == "#FFD60A")
    }

    @Test func closedShapesUseAndroidParityFillOpacity() {
        #expect(drawingFillOpacity(for: .polygon) == 0.2)
        #expect(drawingFillOpacity(for: .rectangle) == 0.2)
        #expect(drawingFillOpacity(for: .ellipse) == 0.2)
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

    private func polygonDrawing(id: String) -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: .polygon,
            points: [point(0, 0), point(0, 100), point(100, 100)]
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
