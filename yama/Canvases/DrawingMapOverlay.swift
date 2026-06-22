import SwiftUI
#if canImport(MapLibre)
import CoreLocation
@preconcurrency import MapLibre
#endif

enum ActiveStrokeEndpointHandle: Equatable, Sendable {
    case start
    case end
}

enum DrawingGestureHandleTarget: Equatable, Sendable {
    case drawingHandle(DrawingHitTarget)
    case activeStrokeVertex(Int)
    case activeStrokeEndpoint(ActiveStrokeEndpointHandle)
}

struct DrawingActionDownResolution: Equatable, Sendable {
    let activeStrokeDraggableTarget: DrawingGestureHandleTarget?
    let selectedDrawingDraggableTarget: DrawingGestureHandleTarget?
    let completedDrawingHit: DrawingHitResult?
    let shouldHandleInOverlay: Bool

    var draggableHandleTarget: DrawingGestureHandleTarget? {
        activeStrokeDraggableTarget ?? selectedDrawingDraggableTarget
    }

    var hasDraggableTarget: Bool {
        draggableHandleTarget != nil
    }
}

func shouldHandleMissedDrawingTouchInOverlay(
    mode: DrawingToolMode,
    hasSelection: Bool = false
) -> Bool {
    switch mode {
    case .hand:
        hasSelection
    case .poi, .eraser, .line, .polygon, .rectangle, .ellipse:
        true
    }
}

func resolveDrawingActionDown(
    canvasState: DrawingCanvasState,
    touch: ScreenPoint,
    viewport: HandleViewport?,
    projector: (GeoPoint) -> ScreenPoint?
) -> DrawingActionDownResolution {
    let projectedDrawings = projectedDrawings(for: canvasState, projector: projector)
    let visibleHandlesByDrawingID = visibleHandleOverridesForSelectedDrawing(
        canvasState: canvasState,
        viewport: viewport,
        projector: projector
    )
    let activeStrokeDraggableTarget = resolveActiveStrokeDraggableHandleTarget(
        canvasState: canvasState,
        touch: touch,
        viewport: viewport,
        projector: projector
    )
    let selectedDrawingDraggableTarget = resolveSelectedDraggableHandleTarget(
        canvasState: canvasState,
        touch: touch,
        projectedDrawings: projectedDrawings,
        visibleHandlesByDrawingID: visibleHandlesByDrawingID,
        projector: projector
    )
    let completedDrawingHit = resolveCompletedDrawingHitTarget(
        touch: touch,
        projectedDrawings: projectedDrawings,
        visibleHandlesByDrawingID: visibleHandlesByDrawingID
    )

    let shouldHandleInOverlay: Bool
    if activeStrokeDraggableTarget != nil || selectedDrawingDraggableTarget != nil {
        shouldHandleInOverlay = true
    } else if let completedDrawingHit {
        shouldHandleInOverlay = !shouldPassTouchThroughToCompletedHitTarget(
            canvasState: canvasState,
            hitTarget: completedDrawingHit.target
        )
    } else {
        shouldHandleInOverlay = shouldHandleMissedDrawingTouchInOverlay(
            mode: canvasState.selectedTool,
            hasSelection: canvasState.selectedDrawingID != nil
        )
    }

    return DrawingActionDownResolution(
        activeStrokeDraggableTarget: activeStrokeDraggableTarget,
        selectedDrawingDraggableTarget: selectedDrawingDraggableTarget,
        completedDrawingHit: completedDrawingHit,
        shouldHandleInOverlay: shouldHandleInOverlay
    )
}

func updateDrawingForHandleDrag(
    canvasState: DrawingCanvasState,
    target: DrawingGestureHandleTarget,
    newPoint: GeoPoint,
    previousPoint: GeoPoint?,
    historyRecorded: Bool,
    continuationActivated: Bool
) -> (previousPoint: GeoPoint, historyRecorded: Bool) {
    switch target {
    case let .activeStrokeEndpoint(endpoint):
        if continuationActivated,
           canvasState.selectedTool == .line,
           canvasState.hasActiveStroke {
            canvasState.appendPoint(newPoint)
            return (newPoint, historyRecorded)
        }

        let vertexIndex = endpoint == .start ? 0 : canvasState.activeStroke.count - 1
        if canvasState.activeStroke.indices.contains(vertexIndex),
           canvasState.activeStroke[vertexIndex] != newPoint {
            if !historyRecorded {
                canvasState.beginActiveStrokeEdit()
            }
            canvasState.updateActiveStrokeVertex(vertexIndex: vertexIndex, newPoint: newPoint)
            return (newPoint, true)
        }

    case let .activeStrokeVertex(vertexIndex):
        if canvasState.activeStroke.indices.contains(vertexIndex),
           canvasState.activeStroke[vertexIndex] != newPoint {
            if !historyRecorded {
                canvasState.beginActiveStrokeEdit()
            }
            canvasState.updateActiveStrokeVertex(vertexIndex: vertexIndex, newPoint: newPoint)
            return (newPoint, true)
        }

    case let .drawingHandle(drawingTarget):
        switch drawingTarget {
        case let .vertex(drawingID, vertexIndex):
            canvasState.updateDrawingVertex(drawingID: drawingID, vertexIndex: vertexIndex, newPoint: newPoint)

        case let .endpoint(drawingID, endpointIndex):
            if continuationActivated,
               isLineEndpointContinuationActive(canvasState: canvasState, target: target) {
                canvasState.appendPoint(newPoint)
            } else {
                canvasState.updateDrawingVertex(drawingID: drawingID, vertexIndex: endpointIndex, newPoint: newPoint)
            }

        case let .rectangleCorner(drawingID, corner):
            canvasState.updateRectangleCorner(drawingID: drawingID, corner: corner, newPoint: newPoint)

        case let .ellipseAxisHandle(drawingID, axis):
            canvasState.updateEllipseAxisHandle(drawingID: drawingID, axis: axis, newPoint: newPoint)

        case let .shapeRotateHandle(drawingID):
            canvasState.updateShapeRotation(drawingID: drawingID, newHandlePoint: newPoint)

        case let .ellipseCenter(drawingID), let .drawingBody(drawingID):
            guard let previousPoint else {
                return (newPoint, historyRecorded)
            }
            canvasState.translateDrawing(
                drawingID: drawingID,
                target: drawingTarget,
                deltaLatitude: newPoint.latitude - previousPoint.latitude,
                deltaLongitude: newPoint.longitude - previousPoint.longitude
            )

        case .segment, .locationPuck:
            break
        }
    }

    return (newPoint, historyRecorded)
}

func beginHandleEditTransactionIfNeeded(
    canvasState: DrawingCanvasState,
    target: DrawingGestureHandleTarget
) {
    guard case let .drawingHandle(drawingTarget) = target,
          !isLineEndpointContinuationActive(canvasState: canvasState, target: target) else {
        return
    }
    canvasState.beginEditTransaction(target: drawingTarget)
}

func isLineEndpointContinuationTarget(_ target: DrawingGestureHandleTarget) -> Bool {
    switch target {
    case .activeStrokeEndpoint:
        return true
    case let .drawingHandle(drawingTarget):
        if case .endpoint = drawingTarget { return true }
        return false
    case .activeStrokeVertex:
        return false
    }
}

func isLineEndpointContinuationActive(
    canvasState: DrawingCanvasState,
    target: DrawingGestureHandleTarget
) -> Bool {
    guard case let .drawingHandle(drawingTarget) = target,
          case let .endpoint(drawingID, _) = drawingTarget,
          canvasState.selectedTool == .line else {
        return false
    }
    return canvasState.continuedDrawingSession?.sourceDrawingID == drawingID
}

func maybeBeginLineEndpointContinuation(
    canvasState: DrawingCanvasState,
    target: DrawingGestureHandleTarget
) {
    switch target {
    case let .activeStrokeEndpoint(endpoint):
        guard canvasState.selectedTool == .line, canvasState.hasActiveStroke else {
            return
        }
        if endpoint == .start {
            canvasState.reverseActiveStroke()
        }
    case .activeStrokeVertex:
        break
    case let .drawingHandle(drawingTarget):
        guard case .endpoint = drawingTarget,
              canvasState.selectedTool == .line,
              canvasState.continuedDrawingSession == nil else {
            return
        }
        _ = canvasState.beginContinuation(target: drawingTarget)
    }
}

func trySelectCompletedDrawingAtTap(
    canvasState: DrawingCanvasState,
    touch: ScreenPoint,
    viewport: HandleViewport?,
    projector: (GeoPoint) -> ScreenPoint?
) -> Bool {
    let projectedDrawings = projectedDrawings(for: canvasState, projector: projector)
    let hit = resolveCompletedDrawingHitTarget(
        touch: touch,
        projectedDrawings: projectedDrawings,
        visibleHandlesByDrawingID: visibleHandleOverridesForSelectedDrawing(
            canvasState: canvasState,
            viewport: viewport,
            projector: projector
        )
    )

    if let hit {
        if canvasState.beginContinuation(target: hit.target) {
            return true
        }

        switch hit.target {
        case let .drawingBody(drawingID),
             let .ellipseCenter(drawingID),
             let .shapeRotateHandle(drawingID),
             let .vertex(drawingID, _),
             let .endpoint(drawingID, _),
             let .segment(drawingID, _),
             let .rectangleCorner(drawingID, _),
             let .ellipseAxisHandle(drawingID, _):
            canvasState.selectDrawing(drawingID, target: hit.target)
            return true
        case .locationPuck:
            break
        }
    }

    if canvasState.selectedDrawingID != nil {
        canvasState.clearSelectionState()
        return true
    }

    canvasState.clearSelectionState()
    return false
}

private let passThroughBodyDraggableModes = Set<DrawingFeatureType>()

private func shouldPassTouchThroughToCompletedHitTarget(
    canvasState: DrawingCanvasState,
    hitTarget: DrawingHitTarget
) -> Bool {
    guard let selectedDrawingID = canvasState.selectedDrawingID,
          let selectedDrawingFeatureType = canvasState.drawings.first(where: { $0.id == selectedDrawingID })?.featureType else {
        return false
    }
    return shouldPassTouchThroughToHitTarget(
        selectedDrawingID: selectedDrawingID,
        selectedDrawingFeatureType: selectedDrawingFeatureType,
        hitTarget: hitTarget
    )
}

private func shouldPassTouchThroughToHitTarget(
    selectedDrawingID: String,
    selectedDrawingFeatureType: DrawingFeatureType,
    hitTarget: DrawingHitTarget
) -> Bool {
    switch hitTarget {
    case .vertex, .endpoint, .rectangleCorner, .ellipseCenter, .ellipseAxisHandle, .shapeRotateHandle, .segment, .locationPuck:
        false
    case let .drawingBody(drawingID):
        drawingID == selectedDrawingID && passThroughBodyDraggableModes.contains(selectedDrawingFeatureType)
    }
}

private func resolveCompletedDrawingHitTarget(
    touch: ScreenPoint,
    projectedDrawings: [ProjectedDrawing],
    visibleHandlesByDrawingID: [String: [ProjectedHandle]]
) -> DrawingHitResult? {
    resolvePreferredHitTarget(
        tap: touch,
        projectedDrawings: projectedDrawings,
        visibleHandlesByDrawingID: visibleHandlesByDrawingID
    )
}

private func resolveSelectedDraggableHandleTarget(
    canvasState: DrawingCanvasState,
    touch: ScreenPoint,
    projectedDrawings: [ProjectedDrawing],
    visibleHandlesByDrawingID: [String: [ProjectedHandle]],
    projector: (GeoPoint) -> ScreenPoint?
) -> DrawingGestureHandleTarget? {
    guard let selectedDrawingID = canvasState.selectedDrawingID,
          !canvasState.hasActiveStroke,
          let selectedDrawing = canvasState.drawings.first(where: { $0.id == selectedDrawingID }) else {
        return nil
    }

    if selectedDrawing.isParametricShape {
        if let handleHit = resolveParametricHandleHit(drawing: selectedDrawing, tap: touch, projector: projector) {
            return .drawingHandle(handleHit.target)
        }

        guard let projectedDrawing = projectedDrawings.first(where: { $0.drawing.id == selectedDrawingID }),
              let bodyHit = DrawingHitTesting.nearestDrawingBodyHit(tap: touch, drawings: [projectedDrawing]),
              case .drawingBody = bodyHit.target else {
            return nil
        }
        return .drawingHandle(bodyHit.target)
    }

    guard let projectedDrawing = projectedDrawings.first(where: { $0.drawing.id == selectedDrawingID }),
          let hit = resolvePreferredHitTarget(
            tap: touch,
            projectedDrawings: [projectedDrawing],
            visibleHandlesByDrawingID: visibleHandlesByDrawingID
          ) else {
        return nil
    }

    switch hit.target {
    case .vertex, .endpoint:
        return .drawingHandle(hit.target)
    case .drawingBody:
        if selectedDrawing.featureType == .polygon || selectedDrawing.featureType == .poi {
            return .drawingHandle(hit.target)
        }
        return nil
    case .segment, .rectangleCorner, .ellipseCenter, .ellipseAxisHandle, .shapeRotateHandle, .locationPuck:
        return nil
    }
}

private func resolveActiveStrokeDraggableHandleTarget(
    canvasState: DrawingCanvasState,
    touch: ScreenPoint,
    viewport: HandleViewport?,
    projector: (GeoPoint) -> ScreenPoint?
) -> DrawingGestureHandleTarget? {
    guard (canvasState.selectedTool == .line || canvasState.selectedTool == .polygon),
          canvasState.hasActiveStroke,
          let featureType = canvasState.selectedTool.featureType else {
        return nil
    }

    let visibleHandles = DrawingVisibleHandles.deriveVisibleHandles(
        featureType: featureType,
        points: canvasState.activeStroke,
        context: .activeStroke,
        viewport: viewport,
        projector: projector
    )
    let projectedHandles = visibleHandles.map { handle in
        ProjectedHandle(
            target: .vertex(drawingID: "__active_stroke__", vertexIndex: handle.pointIndex),
            point: handle.screenPoint
        )
    }
    guard let hit = DrawingHitTesting.nearestHandleHit(tap: touch, handles: projectedHandles),
          case let .vertex(_, vertexIndex) = hit.target else {
        return nil
    }

    let visibleHandle = visibleHandles.first(where: { $0.pointIndex == vertexIndex })
    if canvasState.selectedTool == .line {
        switch visibleHandle?.role {
        case .start:
            return .activeStrokeEndpoint(.start)
        case .end:
            return .activeStrokeEndpoint(.end)
        default:
            return .activeStrokeVertex(vertexIndex)
        }
    }

    return .activeStrokeVertex(vertexIndex)
}

private func resolveParametricHandleHit(
    drawing: MapDrawing,
    tap: ScreenPoint,
    projector: (GeoPoint) -> ScreenPoint?
) -> DrawingHitResult? {
    let projectedHandles = drawing.parametricEditHandles().compactMap { handle in
        projector(handle.point).map { screenPoint in
            ProjectedHandle(target: handle.target, point: screenPoint)
        }
    }
    return DrawingHitTesting.nearestHandleHit(tap: tap, handles: projectedHandles)
}

private func visibleHandleOverridesForSelectedDrawing(
    canvasState: DrawingCanvasState,
    viewport: HandleViewport?,
    projector: (GeoPoint) -> ScreenPoint?
) -> [String: [ProjectedHandle]] {
    guard let selectedDrawingID = canvasState.selectedDrawingID,
          let selectedDrawing = canvasState.drawings.first(where: { $0.id == selectedDrawingID }),
          !selectedDrawing.isParametricShape,
          selectedDrawing.featureType == .line || selectedDrawing.featureType == .polygon else {
        return [:]
    }

    let visibleHandles = DrawingVisibleHandles.deriveVisibleHandles(
        featureType: selectedDrawing.featureType,
        points: selectedDrawing.points,
        context: .selectedDrawing,
        viewport: viewport,
        projector: projector
    )

    return [
        selectedDrawing.id: visibleHandles.map { handle in
            let target: DrawingHitTarget
            if selectedDrawing.featureType == .line, handle.role == .start || handle.role == .end {
                target = .endpoint(drawingID: selectedDrawing.id, endpointIndex: handle.pointIndex)
            } else {
                target = .vertex(drawingID: selectedDrawing.id, vertexIndex: handle.pointIndex)
            }
            return ProjectedHandle(target: target, point: handle.screenPoint)
        }
    ]
}

private func projectedDrawings(
    for canvasState: DrawingCanvasState,
    projector: (GeoPoint) -> ScreenPoint?
) -> [ProjectedDrawing] {
    canvasState.drawings.compactMap { drawing in
        drawing.toProjectedDrawing(projector: projector)
    }
}

private func resolvePreferredHitTarget(
    tap: ScreenPoint,
    projectedDrawings: [ProjectedDrawing],
    visibleHandlesByDrawingID: [String: [ProjectedHandle]] = [:]
) -> DrawingHitResult? {
    let vertexHits = projectedDrawings.compactMap { drawing in
        visibleHandleHit(
            tap: tap,
            handles: visibleHandlesByDrawingID[drawing.drawing.id],
            predicate: { target in
                if case .vertex = target { return true }
                return false
            }
        ) ?? DrawingHitTesting.nearestVertexHit(tap: tap, drawing: drawing)
    }
    let endpointHits = projectedDrawings.compactMap { drawing in
        visibleHandleHit(
            tap: tap,
            handles: visibleHandlesByDrawingID[drawing.drawing.id],
            predicate: { target in
                if case .endpoint = target { return true }
                return false
            }
        ) ?? DrawingHitTesting.nearestEndpointHit(tap: tap, drawing: drawing)
    }
    let segmentHits = projectedDrawings.compactMap { drawing in
        DrawingHitTesting.nearestSegmentHit(tap: tap, drawing: drawing)
    }
    let bodyHit = DrawingHitTesting.nearestDrawingBodyHit(tap: tap, drawings: projectedDrawings)

    return endpointHits.min(by: { $0.distancePixels < $1.distancePixels })
        ?? vertexHits.min(by: { $0.distancePixels < $1.distancePixels })
        ?? segmentHits.min(by: { $0.distancePixels < $1.distancePixels })
        ?? bodyHit
}

private func visibleHandleHit(
    tap: ScreenPoint,
    handles: [ProjectedHandle]?,
    predicate: (DrawingHitTarget) -> Bool
) -> DrawingHitResult? {
    let filteredHandles = handles?.filter { predicate($0.target) } ?? []
    guard !filteredHandles.isEmpty else {
        return nil
    }
    return DrawingHitTesting.nearestHandleHit(tap: tap, handles: filteredHandles)
}

private extension MapDrawing {
    func toProjectedDrawing(projector: (GeoPoint) -> ScreenPoint?) -> ProjectedDrawing? {
        let projectedPoints = points.compactMap(projector)
        guard !projectedPoints.isEmpty else {
            return nil
        }
        return ProjectedDrawing(drawing: self, points: projectedPoints)
    }
}

struct DrawingMapCanvasOverlay: View {
    let bridge: DrawingMapBridge
    let canvasState: DrawingCanvasState
    let trackedLineDrawingID: String?
    let cameraVersion: Int

    var body: some View {
        ZStack {
            if bridge.mapView != nil {
                overlayContent
            }
        }
        .allowsHitTesting(false)
        .id(cameraVersion)
    }

    @ViewBuilder
    private var overlayContent: some View {
        let handleSnapshot = currentHandleSnapshot
        let continuedDrawingID = canvasState.continuedDrawingSession?.sourceDrawingID
        let selectedDrawing = canvasState.selectedDrawingID.flatMap { selectedID in
            canvasState.drawings.first { $0.id == selectedID && $0.id != continuedDrawingID }
        }

        ForEach(canvasState.drawings, id: \.id) { drawing in
            if drawing.id != continuedDrawingID && drawing.id != selectedDrawing?.id {
                if drawing.id == trackedLineDrawingID, drawing.featureType == .line {
                    drawingStroke(drawing, strokeColor: Color(hex: trackedLineHaloColor) ?? .white, lineWidth: trackedLineHaloWidth)
                    endpointHandleCircles(for: drawing, highlightEndpoints: true)
                }
                drawingStroke(drawing, strokeColor: color(for: drawing.color), lineWidth: drawingLineWidth)
            }
        }

        if let selectedDrawing {
            if selectedDrawing.id == trackedLineDrawingID, selectedDrawing.featureType == .line {
                drawingStroke(selectedDrawing, strokeColor: Color(hex: trackedLineHaloColor) ?? .white, lineWidth: trackedLineHaloWidth)
                endpointHandleCircles(for: selectedDrawing, highlightEndpoints: true)
            }
            if selectedDrawing.featureType != .poi {
                drawingStroke(selectedDrawing, strokeColor: Color(hex: selectionHaloColor) ?? .white, lineWidth: selectionHaloWidth)
            }
            drawingStroke(selectedDrawing, strokeColor: color(for: selectedDrawing.color), lineWidth: drawingLineWidth, showPoiSelectionHalo: selectedDrawing.featureType == .poi)
            selectedDrawingHandles(for: selectedDrawing, snapshot: handleSnapshot)
        }

        let previewPoints = canvasState.activePreviewPoints()
        if !previewPoints.isEmpty,
           let previewFeatureType = previewFeatureType {
            drawingStroke(
                featureType: previewFeatureType,
                points: previewPoints,
                strokeColor: canvasState.selectedTool == .eraser ? (Color(hex: eraserPreviewColor) ?? .gray) : color(for: canvasState.selectedColor),
                lineWidth: canvasState.selectedTool == .eraser ? activeEraserLineWidth : activeDrawingLineWidth
            )
        }

        if canvasState.hasActiveStroke,
           canvasState.selectedTool == .line || canvasState.selectedTool == .polygon {
            visibleHandleCircles(handleSnapshot.activeStrokeHandles, highlightEndpoints: true)
        }
    }

    private var currentHandleSnapshot: DrawingVisibleHandleSnapshot {
        DrawingVisibleHandles.buildSnapshot(
            inputs: DrawingVisibleHandles.buildSnapshotInputs(canvasState: canvasState),
            projector: { bridge.screenPoint(for: $0) },
            viewport: bridge.handleViewport()
        )
    }

    private var previewFeatureType: DrawingFeatureType? {
        switch canvasState.selectedTool {
        case .hand:
            nil
        case .eraser:
            .line
        case .poi:
            .poi
        case .line:
            .line
        case .polygon:
            .polygon
        case .rectangle:
            .rectangle
        case .ellipse:
            .ellipse
        }
    }

    @ViewBuilder
    private func drawingStroke(
        _ drawing: MapDrawing,
        strokeColor: Color,
        lineWidth: Double,
        showPoiSelectionHalo: Bool = false
    ) -> some View {
        drawingStroke(
            featureType: drawing.featureType,
            points: drawing.points,
            strokeColor: strokeColor,
            lineWidth: lineWidth,
            showPoiSelectionHalo: showPoiSelectionHalo
        )
    }

    @ViewBuilder
    private func drawingStroke(
        featureType: DrawingFeatureType,
        points: [GeoPoint],
        strokeColor: Color,
        lineWidth: Double,
        showPoiSelectionHalo: Bool = false
    ) -> some View {
        let projectedPoints = points.compactMap { point in
            bridge.cgPoint(for: point)
        }

        switch featureType {
        case .poi:
            if let point = projectedPoints.first {
                ZStack {
                    if showPoiSelectionHalo {
                        Circle()
                            .stroke(.white, lineWidth: 4)
                            .frame(width: 28, height: 28)
                    }
                    Circle()
                        .fill(strokeColor)
                        .frame(width: 14, height: 14)
                        .overlay {
                            Circle().stroke(.white, lineWidth: 2)
                        }
                }
                .position(point)
            }
        case .line:
            strokedPath(points: projectedPoints, closed: false, strokeColor: strokeColor, lineWidth: lineWidth)
        case .polygon, .rectangle, .ellipse:
            closedShapePath(
                points: projectedPoints,
                strokeColor: strokeColor,
                fillOpacity: drawingFillOpacity(for: featureType),
                lineWidth: lineWidth
            )
        }
    }

    @ViewBuilder
    private func strokedPath(
        points: [CGPoint],
        closed: Bool,
        strokeColor: Color,
        lineWidth: Double
    ) -> some View {
        if let path = drawingPath(points: points, closed: closed) {
            path
                .stroke(strokeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }

    @ViewBuilder
    private func closedShapePath(
        points: [CGPoint],
        strokeColor: Color,
        fillOpacity: Double,
        lineWidth: Double
    ) -> some View {
        if let path = drawingPath(points: points, closed: true) {
            path
                .fill(strokeColor.opacity(fillOpacity))
            path
                .stroke(strokeColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }

    @ViewBuilder
    private func endpointHandleCircles(for drawing: MapDrawing, highlightEndpoints: Bool) -> some View {
        if drawing.featureType == .line, drawing.points.count >= 2 {
            let handles = [
                VisibleHandle(pointIndex: 0, point: drawing.points[0], screenPoint: bridge.screenPoint(for: drawing.points[0]) ?? ScreenPoint(x: 0, y: 0), radius: editHandleRadius, role: .start),
                VisibleHandle(pointIndex: drawing.points.count - 1, point: drawing.points[drawing.points.count - 1], screenPoint: bridge.screenPoint(for: drawing.points[drawing.points.count - 1]) ?? ScreenPoint(x: 0, y: 0), radius: editHandleRadius, role: .end)
            ]
            visibleHandleCircles(handles, highlightEndpoints: highlightEndpoints)
        }
    }

    @ViewBuilder
    private func selectedDrawingHandles(for drawing: MapDrawing, snapshot: DrawingVisibleHandleSnapshot) -> some View {
        if drawing.isParametricShape {
            if let connector = drawing.parametricRotationConnector(),
               let first = bridge.cgPoint(for: connector.0),
               let second = bridge.cgPoint(for: connector.1) {
                Path { path in
                    path.move(to: first)
                    path.addLine(to: second)
                }
                .stroke(Color.white, lineWidth: rotateConnectorWidth)
            }

            ForEach(Array(drawing.parametricEditHandles().enumerated()), id: \.offset) { _, handle in
                if let point = bridge.cgPoint(for: handle.point) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: editHandleRadius * 2, height: editHandleRadius * 2)
                        .position(point)
                }
            }
        } else {
            visibleHandleCircles(snapshot.selectedDrawingHandles[drawing.id] ?? [], highlightEndpoints: true)
        }
    }

    @ViewBuilder
    private func visibleHandleCircles(_ handles: [VisibleHandle], highlightEndpoints: Bool) -> some View {
        ForEach(handles, id: \.pointIndex) { handle in
            Circle()
                .fill(color(for: handle, highlightEndpoints: highlightEndpoints))
                .frame(width: handle.radius * 2, height: handle.radius * 2)
                .position(CGPoint(x: handle.screenPoint.x, y: handle.screenPoint.y))
        }
    }

    private func color(for drawingColor: DrawingColor) -> Color {
        Color(hex: drawingColor.hex) ?? .red
    }

    private func color(for handle: VisibleHandle, highlightEndpoints: Bool) -> Color {
        guard highlightEndpoints else {
            return .white
        }
        switch handle.role {
        case .start:
            return Color(hex: activeStartPointColor) ?? .green
        case .end:
            return Color(hex: activeLatestPointColor) ?? .red
        case .intermediate:
            return .white
        }
    }
}

private let activeDrawingLineWidth = 4.0
private let drawingLineWidth = 3.0
private let activeEraserLineWidth = 8.0
private let editHandleRadius = 10.0
private let selectionHaloWidth = 8.0
private let rotateConnectorWidth = 2.0
private let eraserPreviewColor = "#D1D1D6"
private let selectionHaloColor = "#FFFFFF"
func drawingFillOpacity(for featureType: DrawingFeatureType) -> Double {
    switch featureType {
    case .polygon, .rectangle, .ellipse:
        closedDrawingFillOpacity
    case .poi, .line:
        0
    }
}

func drawingPath(points: [CGPoint], closed: Bool) -> Path? {
    guard points.count >= 2 else {
        return nil
    }

    return Path { path in
        path.move(to: points[0])
        for point in points.dropFirst() {
            path.addLine(to: point)
        }
        if closed {
            path.closeSubpath()
        }
    }
}

private let closedDrawingFillOpacity = 0.4
private let trackedLineHaloColor = "#FFFFFF"
private let trackedLineHaloWidth = 8.0
private let activeStartPointColor = "#34C759"
private let activeLatestPointColor = "#FF3B30"

#if canImport(MapLibre)
@MainActor
final class DrawingMapBridge: NSObject, UIGestureRecognizerDelegate {
    weak var mapView: MLNMapView?

    private var tapRecognizer: UITapGestureRecognizer?
    private var panRecognizer: UIPanGestureRecognizer?
    private var longPressRecognizer: UILongPressGestureRecognizer?

    private var canvasState: DrawingCanvasState?
    private var isEnabled = false
    private var mapBearingDegrees = 0.0
    private var activePanState: ActivePanState?
    private var activeLongPressState: ActiveLongPressState?
    private var previousInteractionEnabledState: InteractionEnabledState?

    func attach(mapView: MLNMapView) {
        self.mapView = mapView
        installRecognizersIfNeeded(on: mapView)
    }

    func updateInteraction(
        canvasState: DrawingCanvasState,
        isEnabled: Bool,
        mapBearingDegrees: Double
    ) {
        self.canvasState = canvasState
        self.isEnabled = isEnabled
        self.mapBearingDegrees = mapBearingDegrees
        tapRecognizer?.isEnabled = isEnabled
        panRecognizer?.isEnabled = isEnabled
        longPressRecognizer?.isEnabled = isEnabled && canvasState.selectedTool == .line
    }

    func geoPoint(for point: CGPoint) -> GeoPoint? {
        guard let mapView else {
            return nil
        }
        let coordinate = mapView.convert(point, toCoordinateFrom: mapView)
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            return nil
        }
        return GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    func cgPoint(for point: GeoPoint) -> CGPoint? {
        guard let mapView else {
            return nil
        }
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        guard CLLocationCoordinate2DIsValid(coordinate) else {
            return nil
        }
        return mapView.convert(coordinate, toPointTo: mapView)
    }

    func screenPoint(for point: GeoPoint) -> ScreenPoint? {
        cgPoint(for: point).map { ScreenPoint(x: $0.x, y: $0.y) }
    }

    func drawingProjector() -> (GeoPoint) -> ScreenPoint? {
        { [weak self] in self?.screenPoint(for: $0) }
    }

    func handleViewport() -> HandleViewport? {
        guard let mapView else {
            return nil
        }
        return HandleViewport(
            minX: 0,
            minY: 0,
            maxX: mapView.bounds.width,
            maxY: mapView.bounds.height,
            marginPixels: DrawingVisibleHandles.handleViewportMarginPixels
        )
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isEnabled,
              let canvasState,
              let mapView else {
            return false
        }

        let location = gestureRecognizer.location(in: mapView)
        let touch = ScreenPoint(x: location.x, y: location.y)
        let resolution = resolveDrawingActionDown(
            canvasState: canvasState,
            touch: touch,
            viewport: handleViewport(),
            projector: drawingProjector()
        )

        if gestureRecognizer === tapRecognizer {
            switch canvasState.selectedTool {
            case .hand:
                return resolution.completedDrawingHit != nil || canvasState.selectedDrawingID != nil
            case .poi, .line, .polygon, .eraser:
                return true
            case .rectangle, .ellipse:
                return false
            }
        }

        if gestureRecognizer === longPressRecognizer {
            guard canvasState.selectedTool == .line else {
                return false
            }
            return canStartBlankFreehandLine(canvasState: canvasState, resolution: resolution) || (resolution.draggableHandleTarget.map(isLineEndpointContinuationTarget) ?? false)
        }

        if gestureRecognizer === panRecognizer {
            switch canvasState.selectedTool {
            case .hand:
                return resolution.hasDraggableTarget
            case .poi:
                return false
            case .line, .polygon:
                return resolution.hasDraggableTarget
            case .rectangle, .ellipse, .eraser:
                return true
            }
        }

        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer !== panRecognizer && gestureRecognizer !== longPressRecognizer
    }

    private func installRecognizersIfNeeded(on mapView: MLNMapView) {
        guard tapRecognizer == nil, panRecognizer == nil, longPressRecognizer == nil else {
            return
        }

        let tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tapRecognizer.delegate = self
        tapRecognizer.cancelsTouchesInView = false
        mapView.addGestureRecognizer(tapRecognizer)
        self.tapRecognizer = tapRecognizer

        let panRecognizer = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        panRecognizer.delegate = self
        panRecognizer.cancelsTouchesInView = false
        mapView.addGestureRecognizer(panRecognizer)
        self.panRecognizer = panRecognizer

        let longPressRecognizer = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        longPressRecognizer.delegate = self
        longPressRecognizer.cancelsTouchesInView = false
        longPressRecognizer.allowableMovement = 8
        mapView.addGestureRecognizer(longPressRecognizer)
        self.longPressRecognizer = longPressRecognizer
    }

    @objc
    private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended,
              isEnabled,
              let canvasState,
              let mapView else {
            return
        }

        let location = recognizer.location(in: mapView)
        let touch = ScreenPoint(x: location.x, y: location.y)
        let projector = drawingProjector()

        switch canvasState.selectedTool {
        case .hand:
            _ = trySelectCompletedDrawingAtTap(
                canvasState: canvasState,
                touch: touch,
                viewport: handleViewport(),
                projector: projector
            )
        case .poi:
            if let point = geoPoint(for: location) {
                canvasState.startStroke(point: point)
            }
        case .line, .polygon:
            if trySelectCompletedDrawingAtTap(
                canvasState: canvasState,
                touch: touch,
                viewport: handleViewport(),
                projector: projector
            ) {
                return
            }
            if let point = geoPoint(for: location) {
                if canvasState.hasActiveStroke {
                    canvasState.appendPoint(point)
                } else {
                    canvasState.startStroke(point: point)
                }
            }
        case .eraser:
            _ = trySelectCompletedDrawingAtTap(
                canvasState: canvasState,
                touch: touch,
                viewport: handleViewport(),
                projector: projector
            )
        case .rectangle, .ellipse:
            break
        }
    }

    @objc
    private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard isEnabled,
              let canvasState,
              let mapView else {
            return
        }

        let location = recognizer.location(in: mapView)
        switch recognizer.state {
        case .began:
            disableMapInteractions(on: mapView)
            switch canvasState.selectedTool {
            case .hand, .line, .polygon:
                let touch = ScreenPoint(x: location.x, y: location.y)
                let resolution = resolveDrawingActionDown(
                    canvasState: canvasState,
                    touch: touch,
                    viewport: handleViewport(),
                    projector: drawingProjector()
                )
                guard let target = resolution.draggableHandleTarget,
                      let mapPoint = geoPoint(for: location) else {
                    restoreMapInteractions(on: mapView)
                    return
                }
                beginHandleEditTransactionIfNeeded(canvasState: canvasState, target: target)
                activePanState = .handleDrag(target: target, lastMapPoint: mapPoint, historyRecorded: false, continuationActivated: false)
            case .eraser:
                if let point = geoPoint(for: location) {
                    canvasState.startStroke(point: point)
                    activePanState = .eraser
                }
            case .rectangle, .ellipse:
                if let point = geoPoint(for: location) {
                    canvasState.startStroke(point: point, rotationDegrees: -mapBearingDegrees)
                    activePanState = .shapeDrag
                }
            case .poi:
                restoreMapInteractions(on: mapView)
            }

        case .changed:
            guard let mapPoint = geoPoint(for: location), let activePanState else {
                return
            }
            switch activePanState {
            case let .handleDrag(target, lastMapPoint, historyRecorded, continuationActivated):
                let result = updateDrawingForHandleDrag(
                    canvasState: canvasState,
                    target: target,
                    newPoint: mapPoint,
                    previousPoint: lastMapPoint,
                    historyRecorded: historyRecorded,
                    continuationActivated: continuationActivated
                )
                self.activePanState = .handleDrag(
                    target: target,
                    lastMapPoint: result.previousPoint,
                    historyRecorded: result.historyRecorded,
                    continuationActivated: continuationActivated
                )
            case .eraser:
                canvasState.appendPoint(mapPoint)
            case .shapeDrag:
                canvasState.updateDragPoint(mapPoint)
            }

        case .ended, .cancelled, .failed:
            defer {
                activePanState = nil
                restoreMapInteractions(on: mapView)
            }
            guard let activePanState else {
                return
            }
            switch activePanState {
            case let .handleDrag(target, _, _, continuationActivated):
                if continuationActivated,
                   isLineEndpointContinuationActive(canvasState: canvasState, target: target) {
                    canvasState.finishStroke()
                    finishFreehandInteraction(on: canvasState)
                } else {
                    canvasState.endEditTransaction()
                    if continuationActivated {
                        finishFreehandInteraction(on: canvasState)
                    }
                }
            case .eraser, .shapeDrag:
                canvasState.finishStroke()
            }

        default:
            break
        }
    }

    @objc
    private func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
        guard isEnabled,
              let canvasState,
              let mapView else {
            return
        }

        let location = recognizer.location(in: mapView)
        let touch = ScreenPoint(x: location.x, y: location.y)

        switch recognizer.state {
        case .began:
            let resolution = resolveDrawingActionDown(
                canvasState: canvasState,
                touch: touch,
                viewport: handleViewport(),
                projector: drawingProjector()
            )
            if let target = resolution.draggableHandleTarget,
               isLineEndpointContinuationTarget(target),
               let mapPoint = geoPoint(for: location) {
                maybeBeginLineEndpointContinuation(canvasState: canvasState, target: target)
                canvasState.beginFreehandHistoryGroup()
                canvasState.updateFreehandContinuationActive(true)
                disableMapInteractions(on: mapView)
                activeLongPressState = .handleContinuation(target: target, lastMapPoint: mapPoint, historyRecorded: false)
                return
            }

            if canStartBlankFreehandLine(canvasState: canvasState, resolution: resolution),
               let mapPoint = geoPoint(for: location) {
                canvasState.startStroke(point: mapPoint)
                canvasState.beginFreehandHistoryGroup()
                canvasState.updateFreehandContinuationActive(true)
                disableMapInteractions(on: mapView)
                activeLongPressState = .blankFreehand
            }

        case .changed:
            guard let mapPoint = geoPoint(for: location), let activeLongPressState else {
                return
            }
            switch activeLongPressState {
            case .blankFreehand:
                canvasState.appendPoint(mapPoint)
            case let .handleContinuation(target, lastMapPoint, historyRecorded):
                let result = updateDrawingForHandleDrag(
                    canvasState: canvasState,
                    target: target,
                    newPoint: mapPoint,
                    previousPoint: lastMapPoint,
                    historyRecorded: historyRecorded,
                    continuationActivated: true
                )
                self.activeLongPressState = .handleContinuation(
                    target: target,
                    lastMapPoint: result.previousPoint,
                    historyRecorded: result.historyRecorded
                )
            }

        case .ended, .cancelled, .failed:
            defer {
                activeLongPressState = nil
                restoreMapInteractions(on: mapView)
            }
            guard let activeLongPressState else {
                return
            }
            switch activeLongPressState {
            case .blankFreehand:
                finishFreehandInteraction(on: canvasState)
            case let .handleContinuation(target, _, _):
                if isLineEndpointContinuationActive(canvasState: canvasState, target: target) {
                    canvasState.finishStroke()
                } else {
                    canvasState.endEditTransaction()
                }
                finishFreehandInteraction(on: canvasState)
            }

        default:
            break
        }
    }

    private func canStartBlankFreehandLine(
        canvasState: DrawingCanvasState,
        resolution: DrawingActionDownResolution
    ) -> Bool {
        canvasState.selectedTool == .line && !canvasState.hasActiveStroke && resolution.draggableHandleTarget == nil
    }

    private func finishFreehandInteraction(on canvasState: DrawingCanvasState) {
        canvasState.endFreehandHistoryGroup()
        canvasState.updateFreehandContinuationActive(false)
    }

    private func disableMapInteractions(on mapView: MLNMapView) {
        guard previousInteractionEnabledState == nil else {
            return
        }
        previousInteractionEnabledState = InteractionEnabledState(
            isScrollEnabled: mapView.isScrollEnabled,
            isZoomEnabled: mapView.isZoomEnabled,
            isRotateEnabled: mapView.isRotateEnabled,
            isPitchEnabled: mapView.isPitchEnabled
        )
        mapView.isScrollEnabled = false
        mapView.isZoomEnabled = false
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false
    }

    private func restoreMapInteractions(on mapView: MLNMapView) {
        guard let previousInteractionEnabledState else {
            return
        }
        mapView.isScrollEnabled = previousInteractionEnabledState.isScrollEnabled
        mapView.isZoomEnabled = previousInteractionEnabledState.isZoomEnabled
        mapView.isRotateEnabled = previousInteractionEnabledState.isRotateEnabled
        mapView.isPitchEnabled = previousInteractionEnabledState.isPitchEnabled
        self.previousInteractionEnabledState = nil
    }
}

private enum ActivePanState {
    case handleDrag(target: DrawingGestureHandleTarget, lastMapPoint: GeoPoint, historyRecorded: Bool, continuationActivated: Bool)
    case eraser
    case shapeDrag
}

private enum ActiveLongPressState {
    case blankFreehand
    case handleContinuation(target: DrawingGestureHandleTarget, lastMapPoint: GeoPoint, historyRecorded: Bool)
}

private struct InteractionEnabledState {
    let isScrollEnabled: Bool
    let isZoomEnabled: Bool
    let isRotateEnabled: Bool
    let isPitchEnabled: Bool
}
#else
@MainActor
final class DrawingMapBridge {
    func updateInteraction(canvasState: DrawingCanvasState, isEnabled: Bool, mapBearingDegrees: Double) {}
}

struct DrawingMapCanvasOverlay: View {
    let bridge: DrawingMapBridge
    let canvasState: DrawingCanvasState
    let trackedLineDrawingID: String?
    let cameraVersion: Int

    var body: some View {
        EmptyView()
    }
}
#endif

private extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6 || cleaned.count == 8 else {
            return nil
        }

        var value: UInt64 = 0
        guard Scanner(string: cleaned).scanHexInt64(&value) else {
            return nil
        }

        let red: UInt64
        let green: UInt64
        let blue: UInt64
        let alpha: UInt64

        if cleaned.count == 8 {
            red = (value & 0xFF00_0000) >> 24
            green = (value & 0x00FF_0000) >> 16
            blue = (value & 0x0000_FF00) >> 8
            alpha = value & 0x0000_00FF
        } else {
            red = (value & 0xFF00_00) >> 16
            green = (value & 0x00FF_00) >> 8
            blue = value & 0x0000_FF
            alpha = 0xFF
        }

        self.init(
            .sRGB,
            red: Double(red) / 255,
            green: Double(green) / 255,
            blue: Double(blue) / 255,
            opacity: Double(alpha) / 255
        )
    }
}
