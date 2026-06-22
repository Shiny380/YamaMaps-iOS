import Foundation

enum VisibleHandleContext: Equatable, Sendable {
    case activeStroke
    case selectedDrawing
}

enum VisibleHandleRole: Equatable, Sendable {
    case start
    case end
    case intermediate
}

struct ProjectedVertexHandle: Equatable, Sendable {
    let pointIndex: Int
    let point: GeoPoint
    let screenPoint: ScreenPoint
}

struct VisibleHandle: Equatable, Sendable {
    let pointIndex: Int
    let point: GeoPoint
    let screenPoint: ScreenPoint
    let radius: Double
    let role: VisibleHandleRole
}

struct DrawingVisibleHandleSnapshot: Equatable, Sendable {
    let activeStrokeHandles: [VisibleHandle]
    let selectedDrawingHandles: [String: [VisibleHandle]]

    init(
        activeStrokeHandles: [VisibleHandle] = [],
        selectedDrawingHandles: [String: [VisibleHandle]] = [:]
    ) {
        self.activeStrokeHandles = activeStrokeHandles
        self.selectedDrawingHandles = selectedDrawingHandles
    }
}

struct DrawingVisibleHandleSnapshotInputs: Equatable, Sendable {
    let drawings: [MapDrawing]
    let selectedDrawingID: String?
    let selectedTool: DrawingToolMode
    let activeStroke: [GeoPoint]

    init(
        drawings: [MapDrawing] = [],
        selectedDrawingID: String? = nil,
        selectedTool: DrawingToolMode = .hand,
        activeStroke: [GeoPoint] = []
    ) {
        self.drawings = drawings
        self.selectedDrawingID = selectedDrawingID
        self.selectedTool = selectedTool
        self.activeStroke = activeStroke
    }

    var hasActiveStroke: Bool {
        !activeStroke.isEmpty
    }
}

struct DrawingVisibleHandleSnapshotRebuildRequest: Equatable, Sendable {
    let viewportVersion: Int
    let inputs: DrawingVisibleHandleSnapshotInputs
}

struct HandleViewport: Equatable, Sendable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double
    let marginPixels: Double

    init(minX: Double, minY: Double, maxX: Double, maxY: Double, marginPixels: Double = 0) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
        self.marginPixels = marginPixels
    }

    func contains(_ point: ScreenPoint) -> Bool {
        point.x >= minX - marginPixels &&
            point.x <= maxX + marginPixels &&
            point.y >= minY - marginPixels &&
            point.y <= maxY + marginPixels
    }
}

enum DrawingVisibleHandles {
    static let endpointHandleRadiusPixels = 10.0
    static let defaultIntermediateHandleRadiusPixels = 8.0
    static let minimumIntermediateHandleRadiusPixels = 4.0
    static let minimumVisibleHandleSpacingPixels = 28.0
    static let maximumVisibleHandlesPerShape = 32
    static let maximumDeclutterSpacingPixels = 10_000.0
    static let handleSpacingGrowthFactor = 1.35
    static let handleViewportMarginPixels = 24.0

    static func buildSnapshotInputs(canvasState: DrawingCanvasState) -> DrawingVisibleHandleSnapshotInputs {
        DrawingVisibleHandleSnapshotInputs(
            drawings: canvasState.drawings,
            selectedDrawingID: canvasState.selectedDrawingID,
            selectedTool: canvasState.selectedTool,
            activeStroke: canvasState.activeStroke
        )
    }

    static func buildSnapshotRebuildRequest(
        canvasState: DrawingCanvasState,
        viewportVersion: Int
    ) -> DrawingVisibleHandleSnapshotRebuildRequest {
        DrawingVisibleHandleSnapshotRebuildRequest(
            viewportVersion: viewportVersion,
            inputs: buildSnapshotInputs(canvasState: canvasState)
        )
    }

    static func buildSnapshot(
        inputs: DrawingVisibleHandleSnapshotInputs,
        projector: (GeoPoint) -> ScreenPoint?,
        viewport: HandleViewport? = nil
    ) -> DrawingVisibleHandleSnapshot {
        let activeStrokeHandles: [VisibleHandle]
        if inputs.hasActiveStroke,
           let featureType = inputs.selectedTool.featureType,
           featureType == .line || featureType == .polygon {
            activeStrokeHandles = deriveVisibleHandles(
                featureType: featureType,
                points: inputs.activeStroke,
                context: .activeStroke,
                viewport: viewport,
                projector: projector
            )
        } else {
            activeStrokeHandles = []
        }

        let selectedDrawingHandles: [String: [VisibleHandle]]
        if let selectedDrawingID = inputs.selectedDrawingID,
           let drawing = inputs.drawings.first(where: { $0.id == selectedDrawingID }),
           !drawing.isParametricShape,
           drawing.featureType == .line || drawing.featureType == .polygon {
            selectedDrawingHandles = [
                drawing.id: deriveVisibleHandles(
                    featureType: drawing.featureType,
                    points: drawing.points,
                    context: .selectedDrawing,
                    viewport: viewport,
                    projector: projector
                )
            ]
        } else {
            selectedDrawingHandles = [:]
        }

        return DrawingVisibleHandleSnapshot(
            activeStrokeHandles: activeStrokeHandles,
            selectedDrawingHandles: selectedDrawingHandles
        )
    }

    static func projectVertexHandles(
        points: [GeoPoint],
        projector: (GeoPoint) -> ScreenPoint?
    ) -> [ProjectedVertexHandle] {
        points.enumerated().compactMap { index, point in
            projector(point).map { screenPoint in
                ProjectedVertexHandle(pointIndex: index, point: point, screenPoint: screenPoint)
            }
        }
    }

    static func deriveVisibleHandles(
        featureType: DrawingFeatureType,
        points: [GeoPoint],
        context: VisibleHandleContext,
        viewport: HandleViewport? = nil,
        projector: (GeoPoint) -> ScreenPoint?
    ) -> [VisibleHandle] {
        deriveVisibleHandles(
            featureType: featureType,
            projectedPoints: projectVertexHandles(points: points, projector: projector),
            context: context,
            viewport: viewport
        )
    }

    static func deriveVisibleHandles(
        featureType: DrawingFeatureType,
        projectedPoints: [ProjectedVertexHandle],
        context: VisibleHandleContext,
        viewport: HandleViewport? = nil,
        minSpacingPixels: Double = minimumVisibleHandleSpacingPixels,
        maxVisibleHandles: Int = maximumVisibleHandlesPerShape
    ) -> [VisibleHandle] {
        guard !projectedPoints.isEmpty else {
            return []
        }

        let viewportProjectedPoints = viewport.map { viewport in
            projectedPoints.filter { viewport.contains($0.screenPoint) }
        } ?? projectedPoints
        guard !viewportProjectedPoints.isEmpty else {
            return []
        }

        let keepTailEndpoint = shouldKeepTailEndpoint(featureType: featureType, context: context)
        let viewportIndices = Set(viewportProjectedPoints.map(\.pointIndex))
        var requiredIndices = Set<Int>()
        if let firstIndex = projectedPoints.first?.pointIndex, viewportIndices.contains(firstIndex) {
            requiredIndices.insert(firstIndex)
        }
        if keepTailEndpoint,
           projectedPoints.count > 1,
           let lastIndex = projectedPoints.last?.pointIndex,
           viewportIndices.contains(lastIndex) {
            requiredIndices.insert(lastIndex)
        }

        var spacingPixels = minSpacingPixels
        var keptPoints = keepDeclutteredHandles(
            projectedPoints: viewportProjectedPoints,
            requiredIndices: requiredIndices,
            minSpacingPixels: spacingPixels
        )
        while keptPoints.count > maxVisibleHandles, spacingPixels < maximumDeclutterSpacingPixels {
            spacingPixels *= handleSpacingGrowthFactor
            keptPoints = keepDeclutteredHandles(
                projectedPoints: viewportProjectedPoints,
                requiredIndices: requiredIndices,
                minSpacingPixels: spacingPixels
            )
        }

        let cappedPoints = capVisibleHandles(
            handles: keptPoints,
            requiredIndices: requiredIndices,
            maxVisibleHandles: maxVisibleHandles
        )

        return cappedPoints.map { handle in
            VisibleHandle(
                pointIndex: handle.pointIndex,
                point: handle.point,
                screenPoint: handle.screenPoint,
                radius: resolveHandleRadius(
                    handle: handle,
                    projectedPoints: viewportProjectedPoints,
                    spacingPixels: spacingPixels,
                    requiredIndices: requiredIndices
                ),
                role: resolveHandleRole(
                    handle: handle,
                    projectedPoints: projectedPoints,
                    requiredIndices: requiredIndices
                )
            )
        }
    }

    private static func shouldKeepTailEndpoint(
        featureType: DrawingFeatureType,
        context: VisibleHandleContext
    ) -> Bool {
        switch context {
        case .activeStroke:
            featureType == .line || featureType == .polygon
        case .selectedDrawing:
            featureType == .line
        }
    }

    private static func keepDeclutteredHandles(
        projectedPoints: [ProjectedVertexHandle],
        requiredIndices: Set<Int>,
        minSpacingPixels: Double
    ) -> [ProjectedVertexHandle] {
        guard let first = projectedPoints.first else {
            return []
        }

        let lastProjectedPoint = projectedPoints.last!
        let keepLast = requiredIndices.contains(lastProjectedPoint.pointIndex)
        var kept = [first]
        var lastKeptPoint = first

        for candidate in projectedPoints.dropFirst() {
            if keepLast && candidate.pointIndex == lastProjectedPoint.pointIndex {
                continue
            }
            if distance(lastKeptPoint.screenPoint, candidate.screenPoint) >= minSpacingPixels {
                kept.append(candidate)
                lastKeptPoint = candidate
            }
        }

        if keepLast, kept.last?.pointIndex != lastProjectedPoint.pointIndex {
            kept.append(lastProjectedPoint)
        }

        return kept
    }

    private static func capVisibleHandles(
        handles: [ProjectedVertexHandle],
        requiredIndices: Set<Int>,
        maxVisibleHandles: Int
    ) -> [ProjectedVertexHandle] {
        guard handles.count > maxVisibleHandles else {
            return handles
        }

        let requiredHandles = handles.filter { requiredIndices.contains($0.pointIndex) }
        if requiredHandles.count >= maxVisibleHandles {
            return Array(requiredHandles.prefix(maxVisibleHandles))
        }

        let optionalHandles = handles.filter { !requiredIndices.contains($0.pointIndex) }
        let optionalSlots = maxVisibleHandles - requiredHandles.count
        let step = max(1, Int(ceil(Double(optionalHandles.count) / Double(optionalSlots))))
        let sampledOptionalIndices = Set(
            optionalHandles.enumerated()
                .filter { $0.offset % step == 0 }
                .prefix(optionalSlots)
                .map { $0.element.pointIndex }
        )

        return handles.filter { requiredIndices.contains($0.pointIndex) || sampledOptionalIndices.contains($0.pointIndex) }
    }

    private static func resolveHandleRadius(
        handle: ProjectedVertexHandle,
        projectedPoints: [ProjectedVertexHandle],
        spacingPixels: Double,
        requiredIndices: Set<Int>
    ) -> Double {
        if requiredIndices.contains(handle.pointIndex) {
            return endpointHandleRadiusPixels
        }

        guard let handlePosition = projectedPoints.firstIndex(where: { $0.pointIndex == handle.pointIndex }) else {
            return defaultIntermediateHandleRadiusPixels
        }

        let localSpacing = [
            projectedPoints.indices.contains(handlePosition - 1) ? distance(handle.screenPoint, projectedPoints[handlePosition - 1].screenPoint) : nil,
            projectedPoints.indices.contains(handlePosition + 1) ? distance(handle.screenPoint, projectedPoints[handlePosition + 1].screenPoint) : nil
        ]
        .compactMap { $0 }
        .min() ?? spacingPixels

        let normalizedSpacing = max(0, min(1, localSpacing / spacingPixels))
        return minimumIntermediateHandleRadiusPixels +
            ((defaultIntermediateHandleRadiusPixels - minimumIntermediateHandleRadiusPixels) * normalizedSpacing)
    }

    private static func resolveHandleRole(
        handle: ProjectedVertexHandle,
        projectedPoints: [ProjectedVertexHandle],
        requiredIndices: Set<Int>
    ) -> VisibleHandleRole {
        if handle.pointIndex == projectedPoints.first?.pointIndex {
            return .start
        }
        if handle.pointIndex == projectedPoints.last?.pointIndex,
           requiredIndices.contains(handle.pointIndex),
           projectedPoints.last?.pointIndex != projectedPoints.first?.pointIndex {
            return .end
        }
        return .intermediate
    }

    private static func distance(_ first: ScreenPoint, _ second: ScreenPoint) -> Double {
        hypot(first.x - second.x, first.y - second.y)
    }
}
