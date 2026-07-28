import Foundation

struct ScreenPoint: Equatable, Sendable {
    let x: Double
    let y: Double
}

struct ProjectedDrawing: Equatable, Sendable {
    let drawing: MapDrawing
    let points: [ScreenPoint]
}

struct ProjectedHandle: Equatable, Sendable {
    let target: DrawingHitTarget
    let point: ScreenPoint
}

struct DrawingHitResult: Equatable, Sendable {
    let target: DrawingHitTarget
    let distancePixels: Double
}

enum DrawingHitTesting {
    static let defaultDrawingHitRadiusPixels = 22.0
    static let defaultPOIHitRadiusPixels = 30.0
    static let defaultVertexHitRadiusPixels = 24.0
    static let defaultSegmentHitRadiusPixels = 16.0
    static let defaultPuckHitRadiusPixels = 24.0

    static func nearestHandleHit(
        tap: ScreenPoint,
        handles: [ProjectedHandle],
        hitRadiusPixels: Double = defaultVertexHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        let nearest = handles
            .map { handle in
                DrawingHitResult(target: handle.target, distancePixels: distance(tap, handle.point))
            }
            .min(by: { $0.distancePixels < $1.distancePixels })

        guard let nearest,
              nearest.distancePixels <= pointSpaceHitRadius(hitRadiusPixels, screenScale: screenScale) else {
            return nil
        }
        return nearest
    }

    static func nearestDrawingBodyHit(
        tap: ScreenPoint,
        drawings: [ProjectedDrawing],
        hitRadiusPixels: Double = defaultDrawingHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        nearestDrawingBodyHit(
            tap: tap,
            drawings: drawings,
            hitRadiusPixels: hitRadiusPixels,
            screenScale: screenScale,
            predicate: { _ in true }
        )
    }

    static func preferredDrawingBodyHit(
        tap: ScreenPoint,
        drawings: [ProjectedDrawing],
        hitRadiusPixels: Double = defaultDrawingHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        let candidate = drawings
            .compactMap { projected -> (projected: ProjectedDrawing, result: DrawingHitResult, priority: Int)? in
                guard let distancePixels = nearestDistanceToDrawing(tap: tap, projected: projected) else {
                    return nil
                }
                return (
                    projected,
                    DrawingHitResult(
                        target: .drawingBody(drawingID: projected.drawing.id),
                        distancePixels: distancePixels
                    ),
                    bodyHitPriority(projected.drawing.featureType)
                )
            }
            .filter { candidate in
                candidate.result.distancePixels <= bodyHitRadius(
                    featureType: candidate.projected.drawing.featureType,
                    defaultHitRadiusPixels: hitRadiusPixels,
                    screenScale: screenScale
                )
            }
            .min { lhs, rhs in
                if lhs.priority == rhs.priority {
                    return lhs.result.distancePixels < rhs.result.distancePixels
                }
                return lhs.priority < rhs.priority
            }

        return candidate?.result
    }

    static func nearestVertexHit(
        tap: ScreenPoint,
        drawing: ProjectedDrawing,
        hitRadiusPixels: Double = defaultVertexHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        guard drawing.drawing.featureType != .rectangle,
              drawing.drawing.featureType != .ellipse,
              drawing.drawing.featureType != .poi else {
            return nil
        }

        guard let indexedDistance = drawing.points.enumerated()
            .map({ ($0.offset, distance(tap, $0.element)) })
            .min(by: { $0.1 < $1.1 }),
              indexedDistance.1 <= pointSpaceHitRadius(hitRadiusPixels, screenScale: screenScale) else {
            return nil
        }

        return DrawingHitResult(
            target: .vertex(drawingID: drawing.drawing.id, vertexIndex: indexedDistance.0),
            distancePixels: indexedDistance.1
        )
    }

    static func nearestSegmentHit(
        tap: ScreenPoint,
        drawing: ProjectedDrawing,
        hitRadiusPixels: Double = defaultSegmentHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        let segments = screenSegments(for: drawing)
        guard let nearest = segments.enumerated()
            .map({ ($0.offset, pointToSegmentDistance(point: tap, start: $0.element.0, end: $0.element.1)) })
            .min(by: { $0.1 < $1.1 }),
              nearest.1 <= pointSpaceHitRadius(hitRadiusPixels, screenScale: screenScale) else {
            return nil
        }

        return DrawingHitResult(
            target: .segment(drawingID: drawing.drawing.id, segmentIndex: nearest.0),
            distancePixels: nearest.1
        )
    }

    static func nearestEndpointHit(
        tap: ScreenPoint,
        drawing: ProjectedDrawing,
        hitRadiusPixels: Double = defaultVertexHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        guard drawing.drawing.featureType == .line, drawing.points.count >= 2 else {
            return nil
        }

        let endpoints = [0, drawing.points.count - 1]
        guard let nearest = endpoints
            .map({ ($0, distance(tap, drawing.points[$0])) })
            .min(by: { $0.1 < $1.1 }),
              nearest.1 <= pointSpaceHitRadius(hitRadiusPixels, screenScale: screenScale) else {
            return nil
        }

        return DrawingHitResult(
            target: .endpoint(drawingID: drawing.drawing.id, endpointIndex: nearest.0),
            distancePixels: nearest.1
        )
    }

    static func locationPuckHit(
        tap: ScreenPoint,
        puck: ScreenPoint,
        hitRadiusPixels: Double = defaultPuckHitRadiusPixels,
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        let distancePixels = distance(tap, puck)
        guard distancePixels <= pointSpaceHitRadius(hitRadiusPixels, screenScale: screenScale) else {
            return nil
        }
        return DrawingHitResult(target: .locationPuck, distancePixels: distancePixels)
    }

    static func resolvePreferredHitTarget(
        endpointHit: DrawingHitResult?,
        vertexHit: DrawingHitResult?,
        segmentHit: DrawingHitResult?,
        bodyHit: DrawingHitResult?
    ) -> DrawingHitResult? {
        endpointHit ?? vertexHit ?? segmentHit ?? bodyHit
    }

    static func resolvePreferredBrowseHitTarget(
        tap: ScreenPoint,
        drawings: [ProjectedDrawing],
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        let endpointHit = drawings
            .compactMap { nearestEndpointHit(tap: tap, drawing: $0, screenScale: screenScale) }
            .min(by: { $0.distancePixels < $1.distancePixels })
        let vertexHit = drawings
            .compactMap { nearestVertexHit(tap: tap, drawing: $0, screenScale: screenScale) }
            .min(by: { $0.distancePixels < $1.distancePixels })
        let segmentHit = drawings
            .compactMap { nearestSegmentHit(tap: tap, drawing: $0, screenScale: screenScale) }
            .min(by: { $0.distancePixels < $1.distancePixels })
        let bodyHit = preferredDrawingBodyHit(tap: tap, drawings: drawings, screenScale: screenScale)

        if let bodyHit,
           case let .drawingBody(drawingID) = bodyHit.target,
           drawings.first(where: { $0.drawing.id == drawingID })?.drawing.featureType == .poi {
            return bodyHit
        }

        return resolvePreferredHitTarget(
            endpointHit: endpointHit,
            vertexHit: vertexHit,
            segmentHit: segmentHit,
            bodyHit: bodyHit
        )
    }

    static func resolvePreferredHitTarget(
        tap: ScreenPoint,
        drawing: ProjectedDrawing,
        visibleHandleTargets: [ProjectedHandle] = [],
        screenScale: Double = 1
    ) -> DrawingHitResult? {
        let visibleHandleHit = nearestHandleHit(tap: tap, handles: visibleHandleTargets, screenScale: screenScale)
        let endpointHit = nearestEndpointHit(tap: tap, drawing: drawing, screenScale: screenScale)
        let vertexHit = nearestVertexHit(tap: tap, drawing: drawing, screenScale: screenScale)
        let segmentHit = nearestSegmentHit(tap: tap, drawing: drawing, screenScale: screenScale)
        let bodyHit = preferredDrawingBodyHit(tap: tap, drawings: [drawing], screenScale: screenScale)

        if let visibleHandleHit {
            switch visibleHandleHit.target {
            case .endpoint:
                return visibleHandleHit
            case .vertex:
                return endpointHit ?? visibleHandleHit
            default:
                return visibleHandleHit
            }
        }

        return resolvePreferredHitTarget(
            endpointHit: endpointHit,
            vertexHit: vertexHit,
            segmentHit: segmentHit,
            bodyHit: bodyHit
        )
    }

    private static func bodyHitPriority(_ featureType: DrawingFeatureType) -> Int {
        switch featureType {
        case .poi:
            return 0
        case .line:
            return 1
        case .polygon, .rectangle, .ellipse:
            return 2
        }
    }

    private static func bodyHitRadius(
        featureType: DrawingFeatureType,
        defaultHitRadiusPixels: Double,
        screenScale: Double
    ) -> Double {
        let basePixels: Double
        switch featureType {
        case .poi:
            basePixels = max(defaultHitRadiusPixels, defaultPOIHitRadiusPixels)
        case .line, .polygon, .rectangle, .ellipse:
            basePixels = defaultHitRadiusPixels
        }
        return pointSpaceHitRadius(basePixels, screenScale: screenScale)
    }

    private static func pointSpaceHitRadius(_ hitRadiusPixels: Double, screenScale: Double) -> Double {
        hitRadiusPixels / max(screenScale, 1)
    }

    private static func nearestDistanceToDrawing(tap: ScreenPoint, projected: ProjectedDrawing) -> Double? {
        let points = projected.points
        guard !points.isEmpty else {
            return nil
        }
        if points.count == 1 {
            return distance(tap, points[0])
        }
        if isClosedShape(projected.drawing.featureType), pointInPolygon(tap, polygon: points) {
            return 0
        }
        return screenSegments(for: projected)
            .map { pointToSegmentDistance(point: tap, start: $0.0, end: $0.1) }
            .min()
    }

    private static func screenSegments(for drawing: ProjectedDrawing) -> [(ScreenPoint, ScreenPoint)] {
        guard drawing.points.count >= 2 else {
            return []
        }

        var segments = Array(zip(drawing.points, drawing.points.dropFirst()))
        if isClosedShape(drawing.drawing.featureType), let first = drawing.points.first, let last = drawing.points.last {
            segments.append((last, first))
        }
        return segments
    }

    private static func isClosedShape(_ featureType: DrawingFeatureType) -> Bool {
        featureType == .polygon || featureType == .rectangle || featureType == .ellipse
    }

    private static func pointInPolygon(_ point: ScreenPoint, polygon: [ScreenPoint]) -> Bool {
        guard polygon.count >= 3 else {
            return false
        }

        var isInside = false
        var previous = polygon.last!
        for current in polygon {
            let minY = min(previous.y, current.y)
            let maxY = max(previous.y, current.y)
            let isCandidateEdge = point.y > minY && point.y <= maxY && previous.y != current.y
            if isCandidateEdge {
                let xIntersection = ((point.y - previous.y) * (current.x - previous.x) / (current.y - previous.y)) + previous.x
                if xIntersection >= point.x {
                    isInside.toggle()
                }
            }
            previous = current
        }
        return isInside
    }

    private static func pointToSegmentDistance(point: ScreenPoint, start: ScreenPoint, end: ScreenPoint) -> Double {
        let dx = end.x - start.x
        let dy = end.y - start.y
        if dx == 0, dy == 0 {
            return distance(point, start)
        }

        let t = (((point.x - start.x) * dx) + ((point.y - start.y) * dy)) / ((dx * dx) + (dy * dy))
        let clampedT = max(0, min(1, t))
        let projection = ScreenPoint(x: start.x + (clampedT * dx), y: start.y + (clampedT * dy))
        return distance(point, projection)
    }

    private static func nearestDrawingBodyHit(
        tap: ScreenPoint,
        drawings: [ProjectedDrawing],
        hitRadiusPixels: Double,
        screenScale: Double,
        predicate: (ProjectedDrawing) -> Bool
    ) -> DrawingHitResult? {
        let candidate = drawings
            .filter(predicate)
            .compactMap { projected -> DrawingHitResult? in
                guard let distancePixels = nearestDistanceToDrawing(tap: tap, projected: projected) else {
                    return nil
                }
                return DrawingHitResult(
                    target: .drawingBody(drawingID: projected.drawing.id),
                    distancePixels: distancePixels
                )
            }
            .min(by: { $0.distancePixels < $1.distancePixels })

        guard let candidate,
              case let .drawingBody(drawingID) = candidate.target,
              let featureType = drawings.first(where: { $0.drawing.id == drawingID })?.drawing.featureType,
              candidate.distancePixels <= bodyHitRadius(
                featureType: featureType,
                defaultHitRadiusPixels: hitRadiusPixels,
                screenScale: screenScale
              ) else {
            return nil
        }
        return candidate
    }

    private static func distance(_ first: ScreenPoint, _ second: ScreenPoint) -> Double {
        hypot(first.x - second.x, first.y - second.y)
    }
}
