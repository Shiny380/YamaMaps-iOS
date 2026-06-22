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
    static let defaultDrawingHitRadiusPixels = 28.0
    static let defaultVertexHitRadiusPixels = 30.0
    static let defaultSegmentHitRadiusPixels = 22.0
    static let defaultPuckHitRadiusPixels = 28.0

    static func nearestHandleHit(
        tap: ScreenPoint,
        handles: [ProjectedHandle],
        hitRadiusPixels: Double = defaultVertexHitRadiusPixels
    ) -> DrawingHitResult? {
        let nearest = handles
            .map { handle in
                DrawingHitResult(target: handle.target, distancePixels: distance(tap, handle.point))
            }
            .min(by: { $0.distancePixels < $1.distancePixels })

        guard let nearest, nearest.distancePixels <= hitRadiusPixels else {
            return nil
        }
        return nearest
    }

    static func nearestDrawingBodyHit(
        tap: ScreenPoint,
        drawings: [ProjectedDrawing],
        hitRadiusPixels: Double = defaultDrawingHitRadiusPixels
    ) -> DrawingHitResult? {
        let candidate = drawings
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

        guard let candidate, candidate.distancePixels <= hitRadiusPixels else {
            return nil
        }
        return candidate
    }

    static func nearestVertexHit(
        tap: ScreenPoint,
        drawing: ProjectedDrawing,
        hitRadiusPixels: Double = defaultVertexHitRadiusPixels
    ) -> DrawingHitResult? {
        guard drawing.drawing.featureType != .rectangle,
              drawing.drawing.featureType != .ellipse,
              drawing.drawing.featureType != .poi else {
            return nil
        }

        guard let indexedDistance = drawing.points.enumerated()
            .map({ ($0.offset, distance(tap, $0.element)) })
            .min(by: { $0.1 < $1.1 }),
              indexedDistance.1 <= hitRadiusPixels else {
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
        hitRadiusPixels: Double = defaultSegmentHitRadiusPixels
    ) -> DrawingHitResult? {
        let segments = screenSegments(for: drawing)
        guard let nearest = segments.enumerated()
            .map({ ($0.offset, pointToSegmentDistance(point: tap, start: $0.element.0, end: $0.element.1)) })
            .min(by: { $0.1 < $1.1 }),
              nearest.1 <= hitRadiusPixels else {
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
        hitRadiusPixels: Double = defaultVertexHitRadiusPixels
    ) -> DrawingHitResult? {
        guard drawing.drawing.featureType == .line, drawing.points.count >= 2 else {
            return nil
        }

        let endpoints = [0, drawing.points.count - 1]
        guard let nearest = endpoints
            .map({ ($0, distance(tap, drawing.points[$0])) })
            .min(by: { $0.1 < $1.1 }),
              nearest.1 <= hitRadiusPixels else {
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
        hitRadiusPixels: Double = defaultPuckHitRadiusPixels
    ) -> DrawingHitResult? {
        let distancePixels = distance(tap, puck)
        guard distancePixels <= hitRadiusPixels else {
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

    static func resolvePreferredHitTarget(
        tap: ScreenPoint,
        drawing: ProjectedDrawing,
        visibleHandleTargets: [ProjectedHandle] = []
    ) -> DrawingHitResult? {
        let visibleHandleHit = nearestHandleHit(tap: tap, handles: visibleHandleTargets)
        let endpointHit = nearestEndpointHit(tap: tap, drawing: drawing)
        let vertexHit = nearestVertexHit(tap: tap, drawing: drawing)
        let segmentHit = nearestSegmentHit(tap: tap, drawing: drawing)
        let bodyHit = nearestDrawingBodyHit(tap: tap, drawings: [drawing])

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

    private static func distance(_ first: ScreenPoint, _ second: ScreenPoint) -> Double {
        hypot(first.x - second.x, first.y - second.y)
    }
}
