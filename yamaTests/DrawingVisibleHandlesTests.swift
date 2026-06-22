import Testing
@testable import yama

@MainActor
struct DrawingVisibleHandlesTests {
    @Test func snapshotRebuildRequestIsStableForSameInputs() {
        let canvas = lineCanvasState()

        let first = DrawingVisibleHandles.buildSnapshotRebuildRequest(canvasState: canvas, viewportVersion: 3)
        let second = DrawingVisibleHandles.buildSnapshotRebuildRequest(canvasState: canvas, viewportVersion: 3)

        #expect(first == second)
    }

    @Test func snapshotRebuildRequestChangesWhenViewportVersionChanges() {
        let canvas = lineCanvasState()

        let initial = DrawingVisibleHandles.buildSnapshotRebuildRequest(canvasState: canvas, viewportVersion: 3)
        let updated = DrawingVisibleHandles.buildSnapshotRebuildRequest(canvasState: canvas, viewportVersion: 4)

        #expect(initial != updated)
    }

    @Test func snapshotRebuildRequestChangesWhenGeometryChanges() {
        let canvas = lineCanvasState()
        let initial = DrawingVisibleHandles.buildSnapshotRebuildRequest(canvasState: canvas, viewportVersion: 3)

        canvas.appendPoint(GeoPoint(latitude: -35.998, longitude: 148.002))

        let updated = DrawingVisibleHandles.buildSnapshotRebuildRequest(canvasState: canvas, viewportVersion: 3)

        #expect(initial != updated)
    }

    @Test func deriveVisibleHandlesKeepsAllSparseHandles() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(0, 40, 80, 120),
            context: .activeStroke,
            viewport: viewport(maxX: 160),
            minSpacingPixels: 20,
            maxVisibleHandles: 10
        )

        #expect(handles.map(\.pointIndex) == [0, 1, 2, 3])
        #expect(handles.first?.role == .start)
        #expect(handles.last?.role == .end)
    }

    @Test func deriveVisibleHandlesReducesDenseIntermediateHandles() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(0, 5, 10, 15, 20, 25, 30, 35, 40, 45),
            context: .activeStroke,
            viewport: viewport(maxX: 80),
            minSpacingPixels: 20,
            maxVisibleHandles: 10
        )

        #expect(handles.map(\.pointIndex) == [0, 4, 8, 9])
    }

    @Test func deriveVisibleHandlesAlwaysPreservesLineEndpoints() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(0, 5, 10, 15, 20, 25, 30, 35),
            context: .selectedDrawing,
            viewport: viewport(maxX: 60),
            minSpacingPixels: 24,
            maxVisibleHandles: 3
        )

        #expect(handles.first?.pointIndex == 0)
        #expect(handles.last?.pointIndex == 7)
        #expect(handles.first?.role == .start)
        #expect(handles.last?.role == .end)
    }

    @Test func deriveVisibleHandlesRespectsMaximumVisibleHandleCap() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(0, 10, 20, 30, 40, 50, 60, 70, 80, 90),
            context: .selectedDrawing,
            viewport: viewport(maxX: 100),
            minSpacingPixels: 1,
            maxVisibleHandles: 4
        )

        #expect(handles.count == 4)
        #expect(handles.first?.pointIndex == 0)
        #expect(handles.last?.pointIndex == 9)
    }

    @Test func deriveVisibleHandlesShrinksIntermediateRadiusWhenNeighborsAreDense() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(0, 8, 21, 29, 60),
            context: .activeStroke,
            viewport: viewport(maxX: 80),
            minSpacingPixels: 20,
            maxVisibleHandles: 10
        )

        let denseIntermediate = handles.first(where: { $0.pointIndex == 2 })
        #expect(denseIntermediate?.role == .intermediate)
        #expect((denseIntermediate?.radius ?? 0) < DrawingVisibleHandles.defaultIntermediateHandleRadiusPixels)
        #expect((denseIntermediate?.radius ?? 0) >= DrawingVisibleHandles.minimumIntermediateHandleRadiusPixels)
    }

    @Test func deriveVisibleHandlesKeepsNearEdgePointsInsideViewportMargin() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(-10, 10, 40),
            context: .selectedDrawing,
            viewport: viewport(maxX: 100, marginPixels: 24),
            minSpacingPixels: 1,
            maxVisibleHandles: 10
        )

        #expect(handles.map(\.pointIndex) == [0, 1, 2])
        #expect(handles.first?.role == .start)
    }

    @Test func deriveVisibleHandlesIgnoresOffscreenPointsWhenApplyingCap() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(-300, -250, -200, -150, -100, 10, 40, 70, 180, 230, 280),
            context: .activeStroke,
            viewport: viewport(maxX: 100),
            minSpacingPixels: 1,
            maxVisibleHandles: 3
        )

        #expect(handles.map(\.pointIndex) == [5, 6, 7])
    }

    @Test func deriveVisibleHandlesOnlyPreservesVisibleEndpoint() {
        let handles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(-20, 20, 40, 60),
            context: .selectedDrawing,
            viewport: viewport(maxX: 100, marginPixels: 0),
            minSpacingPixels: 1,
            maxVisibleHandles: 10
        )

        #expect(handles.map(\.pointIndex) == [1, 2, 3])
        #expect(handles.contains(where: { $0.role == .start }) == false)
        #expect(handles.last?.role == .end)
    }

    @Test func deriveVisibleHandlesOffscreenNeighborsDoNotShrinkVisibleRadius() {
        let sparseHandles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(10, 50, 90, 130),
            context: .activeStroke,
            viewport: viewport(maxX: 100, marginPixels: 0),
            minSpacingPixels: 20,
            maxVisibleHandles: 10
        )
        let offscreenDenseHandles = DrawingVisibleHandles.deriveVisibleHandles(
            featureType: .line,
            projectedPoints: projectedHandles(-15, -10, -5, 10, 50, 90, 130, 135, 140),
            context: .activeStroke,
            viewport: viewport(maxX: 100, marginPixels: 0),
            minSpacingPixels: 20,
            maxVisibleHandles: 10
        )

        let sparseVisible = sparseHandles.first(where: { $0.pointIndex == 1 })
        let offscreenDenseVisible = offscreenDenseHandles.first(where: { $0.pointIndex == 4 })

        #expect(sparseVisible?.radius == offscreenDenseVisible?.radius)
    }

    private func lineCanvasState() -> DrawingCanvasState {
        let canvas = DrawingCanvasState()
        canvas.setTool(.line)
        canvas.startStroke(point: GeoPoint(latitude: -36, longitude: 148))
        canvas.appendPoint(GeoPoint(latitude: -35.999, longitude: 148.001))
        return canvas
    }

    private func projectedHandles(_ xs: Double...) -> [ProjectedVertexHandle] {
        xs.enumerated().map { index, x in
            ProjectedVertexHandle(
                pointIndex: index,
                point: GeoPoint(latitude: 0, longitude: Double(index)),
                screenPoint: ScreenPoint(x: x, y: 0)
            )
        }
    }

    private func viewport(
        minX: Double = 0,
        minY: Double = 0,
        maxX: Double,
        maxY: Double = 100,
        marginPixels: Double = 0
    ) -> HandleViewport {
        HandleViewport(minX: minX, minY: minY, maxX: maxX, maxY: maxY, marginPixels: marginPixels)
    }
}
