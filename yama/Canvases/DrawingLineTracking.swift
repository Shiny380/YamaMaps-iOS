import Foundation

enum LineTrackingVisualStyle {
    static let haloRed = 52.0 / 255.0
    static let haloGreen = 199.0 / 255.0
    static let haloBlue = 89.0 / 255.0
    static let haloWidth = 10.0
}

struct LineTrackingResult: Equatable, Sendable {
    let closestPoint: GeoPoint
    let distanceToStartMeters: Double
    let distanceToEndMeters: Double
}

enum TrackedLineTarget: Equatable, Sendable, Codable {
    case drawing(String)
    case savedRoute(recordingID: String, routeRegionID: String?, points: [GeoPoint])
}

enum LineTrackingEffectUpdate: Equatable, Sendable {
    case clearTracking
    case clearDistances
    case recalculate
}

struct LineTrackingEffectResolution: Equatable, Sendable {
    let trackedLineTarget: TrackedLineTarget?
    let trackedLineDistances: LineTrackingResult?
}

func calculateLineTrackingResult(
    drawing: MapDrawing,
    location: GeoPoint
) -> LineTrackingResult? {
    guard drawing.isTrackableLineDrawing else {
        return nil
    }

    let points = drawing.points
    let origin = points[0]
    let localPoints = points.map { lineTrackingLocalPoint(origin: origin, point: $0) }
    let userLocalPoint = lineTrackingLocalPoint(origin: origin, point: location)
    let segmentLengths = zip(localPoints, localPoints.dropFirst()).map { start, end in
        hypot(end.xMeters - start.xMeters, end.yMeters - start.yMeters)
    }

    var cumulativeDistances = [0.0]
    cumulativeDistances.reserveCapacity(points.count)
    for segmentLength in segmentLengths {
        cumulativeDistances.append((cumulativeDistances.last ?? 0) + segmentLength)
    }
    let totalDistance = cumulativeDistances.last ?? 0

    var bestCandidate: LineTrackingCandidate?
    for (index, pair) in zip(localPoints.indices, zip(localPoints, localPoints.dropFirst())) {
        let projection = projectPointOntoSegment(
            point: userLocalPoint,
            segmentStart: pair.0,
            segmentEnd: pair.1
        )
        let distanceToClosestPoint = hypot(
            userLocalPoint.xMeters - projection.point.xMeters,
            userLocalPoint.yMeters - projection.point.yMeters
        )
        let distanceAlongLine = cumulativeDistances[index] + (segmentLengths[index] * projection.t)
        let candidate = LineTrackingCandidate(
            distanceToClosestPointMeters: distanceToClosestPoint,
            result: LineTrackingResult(
                closestPoint: interpolateTrackedGeoPoint(
                    start: points[index],
                    end: points[index + 1],
                    t: projection.t
                ),
                distanceToStartMeters: distanceToClosestPoint + distanceAlongLine,
                distanceToEndMeters: distanceToClosestPoint + (totalDistance - distanceAlongLine)
            )
        )

        if bestCandidate == nil || candidate.distanceToClosestPointMeters < bestCandidate!.distanceToClosestPointMeters {
            bestCandidate = candidate
        }
    }

    return bestCandidate?.result
}

func resolveTrackedLineDrawing(
    drawings: [MapDrawing],
    trackedLineTarget: TrackedLineTarget?,
    activeRecordingRegionID: String? = nil,
    availableSavedRouteRecordingIDs: Set<String>? = nil
) -> MapDrawing? {
    switch trackedLineTarget {
    case nil:
        return nil
    case let .drawing(drawingID):
        return drawings.first(where: { $0.id == drawingID && $0.isTrackableLineDrawing })
    case let .savedRoute(recordingID, routeRegionID, points):
        if let routeRegionID, routeRegionID != activeRecordingRegionID {
            return nil
        }
        if let availableSavedRouteRecordingIDs,
           !availableSavedRouteRecordingIDs.contains(recordingID) {
            return nil
        }
        guard points.count >= 2 else {
            return nil
        }
        return savedRouteTrackingLine(points: points)
    }
}

func resolveLineTrackingEffectUpdate(
    trackedLineTarget: TrackedLineTarget?,
    trackedLineDrawing: MapDrawing?,
    hasUserLocationFix: Bool
) -> LineTrackingEffectUpdate {
    if trackedLineTarget == nil {
        return .clearDistances
    }
    if trackedLineDrawing == nil {
        return .clearTracking
    }
    if !hasUserLocationFix {
        return .clearDistances
    }
    return .recalculate
}

func resolveTrackedLineDrawingID(_ trackedLineTarget: TrackedLineTarget?) -> String? {
    if case let .drawing(drawingID) = trackedLineTarget {
        return drawingID
    }
    return nil
}

func resolveLineTrackingEffectResolution(
    trackedLineTarget: TrackedLineTarget?,
    trackedLineDrawing: MapDrawing?,
    currentLocation: MapCurrentLocation?
) -> LineTrackingEffectResolution {
    let update = resolveLineTrackingEffectUpdate(
        trackedLineTarget: trackedLineTarget,
        trackedLineDrawing: trackedLineDrawing,
        hasUserLocationFix: currentLocation?.hasResolvedProvider == true
    )

    switch update {
    case .clearTracking:
        return LineTrackingEffectResolution(
            trackedLineTarget: nil,
            trackedLineDistances: nil
        )
    case .clearDistances:
        return LineTrackingEffectResolution(
            trackedLineTarget: trackedLineTarget,
            trackedLineDistances: nil
        )
    case .recalculate:
        guard let trackedLineDrawing,
              let currentLocation else {
            return LineTrackingEffectResolution(
                trackedLineTarget: trackedLineTarget,
                trackedLineDistances: nil
            )
        }
        return LineTrackingEffectResolution(
            trackedLineTarget: trackedLineTarget,
            trackedLineDistances: calculateLineTrackingResult(
                drawing: trackedLineDrawing,
                location: GeoPoint(latitude: currentLocation.latitude, longitude: currentLocation.longitude)
            )
        )
    }
}

func resolveTrackedSavedRouteRecordingID(_ trackedLineTarget: TrackedLineTarget?) -> String? {
    if case let .savedRoute(recordingID, _, _) = trackedLineTarget {
        return recordingID
    }
    return nil
}

func canTrackSavedRoute(points: [RecordedTrackPoint]) -> Bool {
    points.count >= 2
}

func isTrackingSelectedDrawing(
    selectedDrawing: MapDrawing?,
    trackedLineTarget: TrackedLineTarget?
) -> Bool {
    if case let .drawing(drawingID) = trackedLineTarget {
        return selectedDrawing?.id == drawingID
    }
    return false
}

func isTrackingSavedRoute(
    recordingID: String,
    trackedLineTarget: TrackedLineTarget?
) -> Bool {
    if case let .savedRoute(trackedRecordingID, _, _) = trackedLineTarget {
        return trackedRecordingID == recordingID
    }
    return false
}

func savedRouteToTrackedLineTarget(
    recordingID: String,
    routeRegionID: String?,
    points: [RecordedTrackPoint]
) -> TrackedLineTarget? {
    let linePoints = points.map { GeoPoint(latitude: $0.latitude, longitude: $0.longitude) }
    guard linePoints.count >= 2 else {
        return nil
    }

    let trimmedRegionID = routeRegionID?.trimmingCharacters(in: .whitespacesAndNewlines)
    let normalizedRegionID = (trimmedRegionID?.isEmpty == false) ? trimmedRegionID : nil
    return .savedRoute(recordingID: recordingID, routeRegionID: normalizedRegionID, points: linePoints)
}

func formatLineTrackingDisplay(
    result: LineTrackingResult?,
    drawing: MapDrawing?
) -> String {
    let startDistance = result.map { formatMeasurementDistance($0.distanceToStartMeters) } ?? "--"
    let endDistance = result.map { formatMeasurementDistance($0.distanceToEndMeters) } ?? "--"
    let totalDistance = drawing?.measurements.lineDistanceMeters.map(formatMeasurementDistance) ?? "--"
    return "start: \(startDistance), end: \(endDistance), total: \(totalDistance)"
}

extension MapDrawing {
    var isTrackableLineDrawing: Bool {
        featureType == .line && points.count >= 2
    }
}

private struct LineTrackingLocalPoint {
    let xMeters: Double
    let yMeters: Double
}

private struct LineTrackingCandidate {
    let distanceToClosestPointMeters: Double
    let result: LineTrackingResult
}

private struct SegmentProjection {
    let point: LineTrackingLocalPoint
    let t: Double
}

private func savedRouteTrackingLine(points: [GeoPoint]) -> MapDrawing {
    MapDrawing(
        id: "tracked-saved-route",
        featureType: .line,
        points: points
    )
}

private func lineTrackingLocalPoint(origin: GeoPoint, point: GeoPoint) -> LineTrackingLocalPoint {
    let averageLatitudeRadians = ((origin.latitude + point.latitude) / 2) * .pi / 180
    return LineTrackingLocalPoint(
        xMeters: (point.longitude - origin.longitude) * 111_320 * cos(averageLatitudeRadians),
        yMeters: (point.latitude - origin.latitude) * 111_320
    )
}

private func projectPointOntoSegment(
    point: LineTrackingLocalPoint,
    segmentStart: LineTrackingLocalPoint,
    segmentEnd: LineTrackingLocalPoint
) -> SegmentProjection {
    let dx = segmentEnd.xMeters - segmentStart.xMeters
    let dy = segmentEnd.yMeters - segmentStart.yMeters
    if dx == 0, dy == 0 {
        return SegmentProjection(point: segmentStart, t: 0)
    }

    let t = (((point.xMeters - segmentStart.xMeters) * dx) + ((point.yMeters - segmentStart.yMeters) * dy)) / ((dx * dx) + (dy * dy))
    let clampedT = min(max(t, 0), 1)
    return SegmentProjection(
        point: LineTrackingLocalPoint(
            xMeters: segmentStart.xMeters + (clampedT * dx),
            yMeters: segmentStart.yMeters + (clampedT * dy)
        ),
        t: clampedT
    )
}

private func interpolateTrackedGeoPoint(start: GeoPoint, end: GeoPoint, t: Double) -> GeoPoint {
    GeoPoint(
        latitude: start.latitude + ((end.latitude - start.latitude) * t),
        longitude: start.longitude + ((end.longitude - start.longitude) * t)
    )
}
