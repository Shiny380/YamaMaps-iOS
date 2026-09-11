import Foundation
import Observation

@MainActor
@Observable
final class DrawingCanvasState {
    private let minimumPointDistanceMeters = 20.0
    private let eraserHitRadiusMeters = 8.0
    private let maximumDrawingHistoryEntries = 100
    private let maximumActiveStrokeHistoryEntries = 200

    private(set) var selectedTool: DrawingToolMode = .hand
    private(set) var selectedColor: DrawingColor = .red
    private(set) var drawings: [MapDrawing] = []
    private(set) var activeStroke: [GeoPoint] = []
    private(set) var isPathSnapEnabled = false
    private(set) var lastPathSnapAnchor: PathSnapAnchor?
    private(set) var selectedDrawingID: String?
    private(set) var selectedHitTarget: DrawingHitTarget?
    private(set) var pendingContextualActionTarget: DrawingHitTarget?
    private(set) var activeEditTransaction: ActiveEditTransaction?
    private(set) var continuedDrawingSession: ContinuedDrawingSession?
    private(set) var isFreehandContinuationActive = false

    private var activeShapeRotationDegrees: Double?
    private var undoHistory: [[MapDrawing]] = []
    private var redoHistory: [[MapDrawing]] = []
    private var activeStrokeUndoHistory: [[GeoPoint]] = []
    private var activeStrokeRedoHistory: [[GeoPoint]] = []
    private var isFreehandHistoryGroupActive = false
    private var hasRecordedFreehandHistoryGroup = false

    var hasActiveStroke: Bool {
        !activeStroke.isEmpty
    }

    var hasDrawings: Bool {
        !drawings.isEmpty
    }

    var hasCanvasContent: Bool {
        hasDrawings || hasActiveStroke
    }

    var canUndo: Bool {
        !undoHistory.isEmpty || canUndoActiveStroke()
    }

    var canRedo: Bool {
        !redoHistory.isEmpty || canRedoActiveStroke()
    }

    var canCompleteActiveShape: Bool {
        switch selectedTool {
        case .hand, .poi, .eraser, .rectangle, .ellipse:
            false
        case .line:
            activeStroke.count >= 2
        case .polygon:
            activeStroke.count >= 3
        }
    }

    var canCancelActiveShape: Bool {
        switch selectedTool {
        case .line, .polygon:
            hasActiveStroke
        case .hand, .poi, .rectangle, .ellipse, .eraser:
            false
        }
    }

    func setTool(_ tool: DrawingToolMode) {
        guard selectedTool != tool else {
            return
        }

        selectedTool = tool
        cancelActiveStroke()
        clearSelectionState()
    }

    func updatePathSnapEnabled(_ enabled: Bool) {
        isPathSnapEnabled = enabled
        if !enabled {
            clearPathSnapAnchor()
        }
    }

    func updatePathSnapAnchor(_ anchor: PathSnapAnchor?) {
        lastPathSnapAnchor = anchor
    }

    func clearPathSnapAnchor() {
        lastPathSnapAnchor = nil
    }

    func setColor(_ color: DrawingColor) {
        if let selectedDrawingID,
           let selectedDrawing = drawings.first(where: { $0.id == selectedDrawingID }) {
            if selectedDrawing.color != color {
                recordHistoryBeforeMutation()
                drawings = drawings.map { drawing in
                    guard drawing.id == selectedDrawingID else {
                        return drawing
                    }
                    return MapDrawing(
                        id: drawing.id,
                        featureType: drawing.featureType,
                        geometry: drawing.geometry,
                        color: color,
                        info: drawing.info,
                        measurements: drawing.measurements
                    )
                }
            }
            selectedColor = color
            return
        }

        selectedColor = color
    }

    func startStroke(point: GeoPoint, rotationDegrees: Double? = nil) {
        if selectedTool == .poi {
            createPOIDrawing(at: point)
            return
        }

        endFreehandHistoryGroup()
        clearActiveStrokeHistory()
        clearPathSnapAnchor()
        activeStroke = [point]
        activeShapeRotationDegrees = (selectedTool == .rectangle || selectedTool == .ellipse) ? rotationDegrees : nil
        isFreehandContinuationActive = false
    }

    func updateDragPoint(_ point: GeoPoint) {
        guard let start = activeStroke.first else {
            return
        }
        clearPathSnapAnchor()
        activeStroke = [start, point]
    }

    func appendPoint(_ point: GeoPoint) {
        guard let lastPoint = activeStroke.last else {
            clearActiveStrokeHistory()
            activeStroke = [point]
            activeShapeRotationDegrees = nil
            return
        }

        guard lastPoint != point, distanceMeters(lastPoint, point) >= minimumPointDistanceMeters else {
            return
        }

        recordActiveStrokeHistoryBeforeMutation()
        activeStroke.append(point)
    }

    func appendPoints(_ points: [GeoPoint]) {
        guard !points.isEmpty else {
            return
        }

        let startedEmpty = activeStroke.isEmpty
        var updatedStroke = activeStroke
        var mutated = false
        var recordedHistory = false

        if startedEmpty {
            clearActiveStrokeHistory()
            activeShapeRotationDegrees = nil
        }

        for point in points {
            guard let lastPoint = updatedStroke.last else {
                updatedStroke = [point]
                mutated = true
                continue
            }

            guard lastPoint != point, distanceMeters(lastPoint, point) >= minimumPointDistanceMeters else {
                continue
            }

            if !startedEmpty && !recordedHistory {
                recordActiveStrokeHistoryBeforeMutation()
                recordedHistory = true
            }

            updatedStroke.append(point)
            mutated = true
        }

        if mutated {
            activeStroke = updatedStroke
        }
    }

    func reverseActiveStroke() {
        guard activeStroke.count >= 2 else {
            return
        }

        if selectedTool == .line || selectedTool == .polygon {
            activeStrokeUndoHistory = appendActiveStrokeHistoryEntry(activeStrokeUndoHistory, snapshot: activeStroke)
            activeStrokeRedoHistory = []
        }

        activeStroke.reverse()
        clearPathSnapAnchor()
    }

    func beginActiveStrokeEdit() {
        guard selectedTool == .line || selectedTool == .polygon else {
            return
        }
        guard !activeStroke.isEmpty else {
            return
        }

        activeStrokeUndoHistory = appendActiveStrokeHistoryEntry(activeStrokeUndoHistory, snapshot: activeStroke)
        activeStrokeRedoHistory = []
        clearPathSnapAnchor()
    }

    func beginFreehandHistoryGroup() {
        guard selectedTool == .line else {
            return
        }
        isFreehandHistoryGroupActive = true
        hasRecordedFreehandHistoryGroup = false
    }

    func endFreehandHistoryGroup() {
        isFreehandHistoryGroupActive = false
        hasRecordedFreehandHistoryGroup = false
    }

    func finishStroke() {
        guard let committedGeometry = buildCommittedShapeGeometry() else {
            endFreehandHistoryGroup()
            activeStroke = []
            activeShapeRotationDegrees = nil
            continuedDrawingSession = nil
            isFreehandContinuationActive = false
            clearPathSnapAnchor()
            return
        }

        let committedPoints = committedGeometry.renderPoints()

        if selectedTool == .eraser {
            eraseDrawingsAlongStroke(committedPoints)
            endFreehandHistoryGroup()
            activeStroke = []
            activeShapeRotationDegrees = nil
            continuedDrawingSession = nil
            isFreehandContinuationActive = false
            clearPathSnapAnchor()
            return
        }

        recordHistoryBeforeMutation()
        if let continuation = continuedDrawingSession {
            drawings = drawings.map { drawing in
                guard drawing.id == continuation.sourceDrawingID,
                      let featureType = selectedTool.featureType else {
                    return drawing
                }

                return drawing.withUpdatedShape(
                    featureType: featureType,
                    geometry: committedGeometry,
                    color: selectedColor
                )
            }
            selectDrawing(continuation.sourceDrawingID)
        } else if let featureType = selectedTool.featureType {
            drawings.append(
                MapDrawing(
                    id: UUID().uuidString,
                    featureType: featureType,
                    geometry: committedGeometry,
                    color: selectedColor
                )
            )
        }

        activeStroke = []
        activeShapeRotationDegrees = nil
        continuedDrawingSession = nil
        isFreehandContinuationActive = false
        clearPathSnapAnchor()
        endFreehandHistoryGroup()
        clearActiveStrokeHistory()
    }

    func updateFreehandContinuationActive(_ active: Bool) {
        isFreehandContinuationActive = active
    }

    func activePreviewPoints() -> [GeoPoint] {
        switch selectedTool {
        case .rectangle, .ellipse:
            buildActiveDragShapeGeometry()?.renderPoints() ?? []
        case .poi, .hand:
            []
        case .polygon, .line, .eraser:
            activeStroke
        }
    }

    func undo() {
        if undoActiveStroke() {
            return
        }

        clearActiveStroke()
        guard let previousSnapshot = undoHistory.last else {
            return
        }

        redoHistory = appendHistoryEntry(redoHistory, snapshot: drawings)
        undoHistory.removeLast()
        applyDrawingSnapshot(previousSnapshot)
    }

    func redo() {
        if redoActiveStroke() {
            return
        }

        clearActiveStroke()
        guard let nextSnapshot = redoHistory.last else {
            return
        }

        undoHistory = appendHistoryEntry(undoHistory, snapshot: drawings)
        redoHistory.removeLast()
        applyDrawingSnapshot(nextSnapshot)
    }

    func cancelActiveStroke() {
        endFreehandHistoryGroup()
        clearActiveStroke()
    }

    func clear(resetHistory: Bool = false) {
        clearSelectionState()
        endFreehandHistoryGroup()
        let hadDrawings = !drawings.isEmpty
        activeStroke = []
        activeShapeRotationDegrees = nil

        if resetHistory {
            drawings = []
            undoHistory = []
            redoHistory = []
            clearActiveStrokeHistory()
            return
        }

        guard hadDrawings else {
            return
        }

        recordHistoryBeforeMutation()
        drawings = []
    }

    func deleteSelectedDrawing() {
        guard let selectedDrawingID,
              drawings.contains(where: { $0.id == selectedDrawingID }) else {
            return
        }

        recordHistoryBeforeMutation()
        drawings.removeAll { $0.id == selectedDrawingID }
        clearSelectionState()
    }

    func resetToDefaults(resetHistory: Bool = true) {
        selectedTool = .hand
        selectedColor = .red
        clear(resetHistory: resetHistory)
    }

    func loadCanvas(
        savedDrawings: [MapDrawing],
        historySnapshot: DrawingHistorySnapshot? = nil,
        selectedTool: DrawingToolMode = .hand
    ) {
        let resolvedHistorySnapshot = historySnapshot ?? DrawingHistorySnapshot()
        self.selectedTool = selectedTool
        drawings = savedDrawings
        clearActiveStroke()
        clearSelectionState()
        undoHistory = resolvedHistorySnapshot.undoHistory
        redoHistory = resolvedHistorySnapshot.redoHistory
    }

    func snapshotDrawings() -> [MapDrawing] {
        drawings
    }

    func snapshotHistory() -> DrawingHistorySnapshot {
        DrawingHistorySnapshot(undoHistory: undoHistory, redoHistory: redoHistory)
    }

    func selectDrawing(_ drawingID: String, target: DrawingHitTarget? = nil) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }) else {
            clearSelectionState()
            return
        }

        selectedTool = .hand
        selectedColor = drawing.color
        selectedDrawingID = drawingID
        selectedHitTarget = target ?? .drawingBody(drawingID: drawingID)
        pendingContextualActionTarget = nil
        activeEditTransaction = nil
    }

    func beginContinuation(target: DrawingHitTarget) -> Bool {
        guard !hasActiveStroke,
              let drawingID = target.drawingID,
              let drawing = drawings.first(where: { $0.id == drawingID }),
              selectedDrawingID == drawingID else {
            return false
        }

        let resumedPoints: [GeoPoint]?
        switch (drawing.featureType, target) {
        case let (.line, .endpoint(_, endpointIndex)):
            if let points = drawing.pointListGeometry, points.count >= 2 {
                resumedPoints = endpointIndex == 0 ? points.reversed() : points
            } else {
                resumedPoints = nil
            }
        case let (.polygon, .vertex(_, vertexIndex)):
            if let points = drawing.pointListGeometry, points.count >= 3, points.indices.contains(vertexIndex) {
                resumedPoints = Array(points.dropFirst(vertexIndex + 1) + points.prefix(vertexIndex + 1))
            } else {
                resumedPoints = nil
            }
        default:
            resumedPoints = nil
        }

        guard let resumedPoints else {
            return false
        }

        clearActiveStrokeHistory()
        activeStroke = resumedPoints
        activeShapeRotationDegrees = nil
        clearPathSnapAnchor()
        selectedTool = drawing.featureType.toolMode
        selectedColor = drawing.color
        selectedDrawingID = nil
        selectedHitTarget = nil
        pendingContextualActionTarget = nil
        activeEditTransaction = nil
        continuedDrawingSession = ContinuedDrawingSession(sourceDrawingID: drawing.id)
        return true
    }

    func beginEditTransaction(target: DrawingHitTarget) {
        guard let drawingID = target.drawingID else {
            return
        }

        activeEditTransaction = ActiveEditTransaction(drawingID: drawingID, target: target)
    }

    func endEditTransaction() {
        if let transaction = activeEditTransaction {
            refreshMeasurements(forDrawingID: transaction.drawingID)
        }
        activeEditTransaction = nil
    }

    func clearSelectionState() {
        selectedDrawingID = nil
        selectedHitTarget = nil
        pendingContextualActionTarget = nil
        activeEditTransaction = nil
    }

    func clearSelectionIfDrawingMissing() {
        syncSelectionFromDrawings()
    }

    func activeStrokeHighlightPoints() -> (GeoPoint?, GeoPoint?) {
        (activeStroke.first, activeStroke.last)
    }

    func updateActiveStrokeVertex(vertexIndex: Int, newPoint: GeoPoint) {
        guard (selectedTool == .line || selectedTool == .polygon),
              activeStroke.indices.contains(vertexIndex),
              activeStroke[vertexIndex] != newPoint else {
            return
        }

        clearPathSnapAnchor()
        activeStroke[vertexIndex] = newPoint
    }

    func updateDrawingVertex(drawingID: String, vertexIndex: Int, newPoint: GeoPoint) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }),
              let points = drawing.pointListGeometry,
              points.indices.contains(vertexIndex),
              points[vertexIndex] != newPoint else {
            return
        }

        let refreshMeasurements = activeEditTransaction == nil
        maybeRecordHistoryForEdit(target: .vertex(drawingID: drawingID, vertexIndex: vertexIndex))
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }

            var updatedPoints = points
            updatedPoints[vertexIndex] = newPoint
            return current.withUpdatedShape(
                geometry: .pointList(updatedPoints),
                refreshMeasurements: refreshMeasurements
            )
        }
    }

    func replaceDrawingPoints(drawingID: String, target: DrawingHitTarget, newPoints: [GeoPoint]) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }),
              let points = drawing.pointListGeometry,
              points != newPoints,
              !newPoints.isEmpty else {
            return
        }

        let refreshMeasurements = activeEditTransaction == nil
        maybeRecordHistoryForEdit(target: target)
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }

            return current.withUpdatedShape(
                geometry: .pointList(newPoints),
                refreshMeasurements: refreshMeasurements
            )
        }
    }

    func translateDrawing(
        drawingID: String,
        target: DrawingHitTarget,
        deltaLatitude: Double,
        deltaLongitude: Double
    ) {
        guard deltaLatitude != 0 || deltaLongitude != 0,
              let drawing = drawings.first(where: { $0.id == drawingID }) else {
            return
        }

        let translatedGeometry = drawing.geometry.translatedBy(
            deltaLatitude: deltaLatitude,
            deltaLongitude: deltaLongitude
        )
        guard translatedGeometry != drawing.geometry else {
            return
        }

        let refreshMeasurements = activeEditTransaction == nil
        maybeRecordHistoryForEdit(target: target)
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }

            return current.withUpdatedShape(
                geometry: translatedGeometry,
                refreshMeasurements: refreshMeasurements
            )
        }
    }

    func updatePOIElevation(drawingID: String, elevationMeters: Double?) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }),
              drawing.featureType == .poi,
              drawing.measurements.poiElevationMeters != elevationMeters else {
            return
        }

        drawings = drawings.map { current in
            current.id == drawingID ? current.withPoiElevationMeters(elevationMeters) : current
        }
    }

    func updateDrawingInfo(drawingID: String, title: String, notes: String) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }) else {
            return
        }

        let updatedInfo = CanvasInfo(
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            notes: notes
        )
        guard drawing.info != updatedInfo else {
            return
        }

        recordHistoryBeforeMutation()
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }
            return MapDrawing(
                id: current.id,
                featureType: current.featureType,
                geometry: current.geometry,
                color: current.color,
                info: updatedInfo,
                measurements: current.measurements
            )
        }
        syncSelectionFromDrawings()
    }

    func updateRectangleCorner(drawingID: String, corner: RectangleCornerHandle, newPoint: GeoPoint) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }),
              let geometry = drawing.geometry.rectangle else {
            return
        }

        let updatedGeometry = geometry.moveCorner(corner, to: newPoint)
        guard updatedGeometry != geometry else {
            return
        }

        let refreshMeasurements = activeEditTransaction == nil
        maybeRecordHistoryForEdit(target: .rectangleCorner(drawingID: drawingID, corner: corner))
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }
            return current.withUpdatedShape(
                geometry: .rectangle(updatedGeometry),
                refreshMeasurements: refreshMeasurements
            )
        }
    }

    func updateEllipseAxisHandle(drawingID: String, axis: EllipseAxis, newPoint: GeoPoint) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }),
              let geometry = drawing.geometry.ellipse else {
            return
        }

        let updatedGeometry = geometry.moveAxisHandle(axis, to: newPoint)
        guard updatedGeometry != geometry else {
            return
        }

        let refreshMeasurements = activeEditTransaction == nil
        maybeRecordHistoryForEdit(target: .ellipseAxisHandle(drawingID: drawingID, axis: axis))
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }
            return current.withUpdatedShape(
                geometry: .ellipse(updatedGeometry),
                refreshMeasurements: refreshMeasurements
            )
        }
    }

    func updateShapeRotation(drawingID: String, newHandlePoint: GeoPoint) {
        guard let drawing = drawings.first(where: { $0.id == drawingID }) else {
            return
        }

        let updatedGeometry: DrawingGeometry
        switch drawing.geometry {
        case let .rectangle(geometry):
            updatedGeometry = .rectangle(geometry.rotateTo(handlePoint: newHandlePoint))
        case let .ellipse(geometry):
            updatedGeometry = .ellipse(geometry.rotateTo(handlePoint: newHandlePoint))
        case .singlePoint, .pointList:
            return
        }

        guard updatedGeometry != drawing.geometry else {
            return
        }

        let refreshMeasurements = activeEditTransaction == nil
        maybeRecordHistoryForEdit(target: .shapeRotateHandle(drawingID: drawingID))
        drawings = drawings.map { current in
            guard current.id == drawingID else {
                return current
            }
            return current.withUpdatedShape(
                geometry: updatedGeometry,
                refreshMeasurements: refreshMeasurements
            )
        }
    }

    private func maybeRecordHistoryForEdit(target: DrawingHitTarget) {
        if let existing = activeEditTransaction {
            if existing.target != target {
                beginEditTransaction(target: target)
            }

            if activeEditTransaction?.historyRecorded == false {
                recordHistoryBeforeMutation()
                if let transaction = activeEditTransaction {
                    activeEditTransaction = ActiveEditTransaction(
                        drawingID: transaction.drawingID,
                        target: transaction.target,
                        historyRecorded: true
                    )
                }
            }
            return
        }

        recordHistoryBeforeMutation()
    }

    private func buildCommittedShapeGeometry() -> DrawingGeometry? {
        switch selectedTool {
        case .hand:
            nil
        case .poi:
            activeStroke.first.map(DrawingGeometry.singlePoint)
        case .line:
            activeStroke.count >= 2 ? .pointList(activeStroke) : nil
        case .polygon:
            activeStroke.count >= 3 ? .pointList(activeStroke) : nil
        case .rectangle, .ellipse:
            buildActiveDragShapeGeometry()
        case .eraser:
            activeStroke.count >= 2 ? .pointList(activeStroke) : nil
        }
    }

    private func createPOIDrawing(at point: GeoPoint) {
        endFreehandHistoryGroup()
        clearActiveStroke()
        clearActiveStrokeHistory()
        continuedDrawingSession = nil
        isFreehandContinuationActive = false

        recordHistoryBeforeMutation()
        let drawingID = UUID().uuidString
        drawings.append(
            MapDrawing(
                id: drawingID,
                featureType: .poi,
                geometry: .singlePoint(point),
                color: selectedColor
            )
        )
        selectedTool = .hand
        selectedDrawingID = drawingID
        selectedHitTarget = .drawingBody(drawingID: drawingID)
        pendingContextualActionTarget = nil
        activeEditTransaction = nil
    }

    private func buildActiveDragShapeGeometry() -> DrawingGeometry? {
        guard activeStroke.count >= 2 else {
            return nil
        }

        let rotationDegrees = activeShapeRotationDegrees ?? 0
        switch selectedTool {
        case .rectangle:
            return .rectangle(
                RectangleGeometry.fromCorners(
                    firstCorner: activeStroke.first!,
                    secondCorner: activeStroke.last!,
                    rotationDegrees: rotationDegrees
                )
            )
        case .ellipse:
            return .ellipse(
                EllipseGeometry.fromCorners(
                    firstCorner: activeStroke.first!,
                    secondCorner: activeStroke.last!,
                    rotationDegrees: rotationDegrees
                )
            )
        default:
            return nil
        }
    }

    private func eraseDrawingsAlongStroke(_ eraserStroke: [GeoPoint]) {
        let remainingDrawings = drawings.filter { drawing in
            !drawingIntersectsEraserPath(drawing: drawing, eraserStroke: eraserStroke, hitRadiusMeters: eraserHitRadiusMeters)
        }

        guard remainingDrawings.count != drawings.count else {
            return
        }

        recordHistoryBeforeMutation()
        drawings = remainingDrawings
        clearSelectionIfDrawingMissing()
    }

    private func recordHistoryBeforeMutation() {
        undoHistory = appendHistoryEntry(undoHistory, snapshot: drawings)
        redoHistory = []
    }

    private func applyDrawingSnapshot(_ snapshot: [MapDrawing]) {
        drawings = snapshot
        syncSelectionFromDrawings()
    }

    private func refreshMeasurements(forDrawingID drawingID: String) {
        drawings = drawings.map { drawing in
            drawing.id == drawingID ? drawing.recalculatingMeasurements() : drawing
        }
    }

    private func syncSelectionFromDrawings() {
        guard let selectedDrawingID else {
            return
        }
        guard let selectedDrawing = drawings.first(where: { $0.id == selectedDrawingID }) else {
            clearSelectionState()
            return
        }
        selectedTool = .hand
        selectedColor = selectedDrawing.color
    }

    private func appendHistoryEntry(_ history: [[MapDrawing]], snapshot: [MapDrawing]) -> [[MapDrawing]] {
        Array((history + [snapshot]).suffix(maximumDrawingHistoryEntries))
    }

    private func undoActiveStroke() -> Bool {
        guard selectedTool == .line || selectedTool == .polygon else {
            return false
        }

        if let previousStroke = activeStrokeUndoHistory.last {
            activeStrokeRedoHistory = appendActiveStrokeHistoryEntry(activeStrokeRedoHistory, snapshot: activeStroke)
            activeStroke = previousStroke
            activeStrokeUndoHistory.removeLast()
            clearPathSnapAnchor()
            return true
        }

        guard !activeStroke.isEmpty else {
            return false
        }

        activeStrokeRedoHistory = appendActiveStrokeHistoryEntry(activeStrokeRedoHistory, snapshot: activeStroke)
        activeStroke = []
        clearPathSnapAnchor()
        return true
    }

    private func redoActiveStroke() -> Bool {
        guard selectedTool == .line || selectedTool == .polygon,
              let nextStroke = activeStrokeRedoHistory.last else {
            return false
        }

        if !activeStroke.isEmpty {
            activeStrokeUndoHistory = appendActiveStrokeHistoryEntry(activeStrokeUndoHistory, snapshot: activeStroke)
        }
        activeStrokeRedoHistory.removeLast()
        activeStroke = nextStroke
        clearPathSnapAnchor()
        return true
    }

    private func clearActiveStroke() {
        endFreehandHistoryGroup()
        activeStroke = []
        activeShapeRotationDegrees = nil
        continuedDrawingSession = nil
        isFreehandContinuationActive = false
        clearPathSnapAnchor()
        clearActiveStrokeHistory()
    }

    private func canUndoActiveStroke() -> Bool {
        (selectedTool == .line || selectedTool == .polygon) && !activeStroke.isEmpty
    }

    private func canRedoActiveStroke() -> Bool {
        (selectedTool == .line || selectedTool == .polygon) && !activeStrokeRedoHistory.isEmpty
    }

    private func clearActiveStrokeHistory() {
        activeStrokeUndoHistory = []
        activeStrokeRedoHistory = []
    }

    private func recordActiveStrokeHistoryBeforeMutation() {
        guard selectedTool == .line || selectedTool == .polygon else {
            return
        }

        if isFreehandHistoryGroupActive, selectedTool == .line {
            if !hasRecordedFreehandHistoryGroup {
                activeStrokeUndoHistory = appendActiveStrokeHistoryEntry(activeStrokeUndoHistory, snapshot: activeStroke)
                activeStrokeRedoHistory = []
                hasRecordedFreehandHistoryGroup = true
            }
            return
        }

        activeStrokeUndoHistory = appendActiveStrokeHistoryEntry(activeStrokeUndoHistory, snapshot: activeStroke)
        activeStrokeRedoHistory = []
    }

    private func appendActiveStrokeHistoryEntry(_ history: [[GeoPoint]], snapshot: [GeoPoint]) -> [[GeoPoint]] {
        Array((history + [snapshot]).suffix(maximumActiveStrokeHistoryEntries))
    }
}

private func distanceMeters(_ first: GeoPoint, _ second: GeoPoint) -> Double {
    segmentDistanceMeters(first, second)
}

private func drawingIntersectsEraserPath(
    drawing: MapDrawing,
    eraserStroke: [GeoPoint],
    hitRadiusMeters: Double
) -> Bool {
    guard !drawing.points.isEmpty else {
        return false
    }

    let drawingSegments = drawingSegments(for: drawing)
    let eraserSegments = zip(eraserStroke, eraserStroke.dropFirst())

    if drawing.featureType != .line,
       eraserStroke.contains(where: { pointInPolygon($0, polygon: drawing.points) }) {
        return true
    }

    for eraserSegment in eraserSegments {
        for drawingSegment in drawingSegments {
            if segmentsWithinDistance(
                aStart: eraserSegment.0,
                aEnd: eraserSegment.1,
                bStart: drawingSegment.0,
                bEnd: drawingSegment.1,
                hitRadiusMeters: hitRadiusMeters
            ) {
                return true
            }
        }
    }

    return false
}

private func drawingSegments(for drawing: MapDrawing) -> [(GeoPoint, GeoPoint)] {
    let points = drawing.points
    guard points.count >= 2 else {
        return []
    }

    let isClosed = drawing.featureType == .polygon || drawing.featureType == .rectangle || drawing.featureType == .ellipse
    var edges = Array(zip(points, points.dropFirst()))
    if isClosed {
        edges.append((points.last!, points.first!))
    }
    return edges
}

private func pointInPolygon(_ point: GeoPoint, polygon: [GeoPoint]) -> Bool {
    guard polygon.count >= 3 else {
        return false
    }

    var inside = false
    var previous = polygon.last!
    for current in polygon {
        let intersects = ((current.latitude > point.latitude) != (previous.latitude > point.latitude)) &&
            (point.longitude < ((previous.longitude - current.longitude) * (point.latitude - current.latitude) / (previous.latitude - current.latitude)) + current.longitude)
        if intersects {
            inside.toggle()
        }
        previous = current
    }
    return inside
}

private func segmentsWithinDistance(
    aStart: GeoPoint,
    aEnd: GeoPoint,
    bStart: GeoPoint,
    bEnd: GeoPoint,
    hitRadiusMeters: Double
) -> Bool {
    let localOrigin = aStart
    let a0 = localPoint(origin: localOrigin, point: aStart)
    let a1 = localPoint(origin: localOrigin, point: aEnd)
    let b0 = localPoint(origin: localOrigin, point: bStart)
    let b1 = localPoint(origin: localOrigin, point: bEnd)

    if segmentsIntersect(a0, a1, b0, b1) {
        return true
    }

    let thresholdSquared = hitRadiusMeters * hitRadiusMeters
    return min(
        min(pointToSegmentDistanceSquared(point: a0, segStart: b0, segEnd: b1), pointToSegmentDistanceSquared(point: a1, segStart: b0, segEnd: b1)),
        min(pointToSegmentDistanceSquared(point: b0, segStart: a0, segEnd: a1), pointToSegmentDistanceSquared(point: b1, segStart: a0, segEnd: a1))
    ) <= thresholdSquared
}

private struct LocalPoint {
    let x: Double
    let y: Double
}

private func localPoint(origin: GeoPoint, point: GeoPoint) -> LocalPoint {
    let averageLatitudeRadians = ((origin.latitude + point.latitude) / 2.0) * .pi / 180.0
    let x = (point.longitude - origin.longitude) * 111_320.0 * cos(averageLatitudeRadians)
    let y = (point.latitude - origin.latitude) * 111_320.0
    return LocalPoint(x: x, y: y)
}

private func segmentsIntersect(_ p1: LocalPoint, _ p2: LocalPoint, _ q1: LocalPoint, _ q2: LocalPoint) -> Bool {
    let o1 = orientation(p1, p2, q1)
    let o2 = orientation(p1, p2, q2)
    let o3 = orientation(q1, q2, p1)
    let o4 = orientation(q1, q2, p2)

    if o1 != o2 && o3 != o4 {
        return true
    }

    return (o1 == 0 && onSegment(p1, q1, p2)) ||
        (o2 == 0 && onSegment(p1, q2, p2)) ||
        (o3 == 0 && onSegment(q1, p1, q2)) ||
        (o4 == 0 && onSegment(q1, p2, q2))
}

private func orientation(_ a: LocalPoint, _ b: LocalPoint, _ c: LocalPoint) -> Int {
    let value = ((b.y - a.y) * (c.x - b.x)) - ((b.x - a.x) * (c.y - b.y))
    if abs(value) < 1e-9 {
        return 0
    }
    return value > 0 ? 1 : 2
}

private func onSegment(_ a: LocalPoint, _ b: LocalPoint, _ c: LocalPoint) -> Bool {
    b.x <= max(a.x, c.x) + 1e-9 &&
        b.x + 1e-9 >= min(a.x, c.x) &&
        b.y <= max(a.y, c.y) + 1e-9 &&
        b.y + 1e-9 >= min(a.y, c.y)
}

private func pointToSegmentDistanceSquared(point: LocalPoint, segStart: LocalPoint, segEnd: LocalPoint) -> Double {
    let dx = segEnd.x - segStart.x
    let dy = segEnd.y - segStart.y
    if dx == 0, dy == 0 {
        let sx = point.x - segStart.x
        let sy = point.y - segStart.y
        return (sx * sx) + (sy * sy)
    }

    let t = (((point.x - segStart.x) * dx) + ((point.y - segStart.y) * dy)) / ((dx * dx) + (dy * dy))
    let clampedT = max(0, min(1, t))
    let projectionX = segStart.x + (clampedT * dx)
    let projectionY = segStart.y + (clampedT * dy)
    let px = point.x - projectionX
    let py = point.y - projectionY
    return (px * px) + (py * py)
}

private extension DrawingFeatureType {
    var toolMode: DrawingToolMode {
        switch self {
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
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
