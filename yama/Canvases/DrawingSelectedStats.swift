import Foundation

struct DrawingStatItem: Equatable, Sendable {
    let label: String
    let value: String
    let copyText: String?

    init(label: String, value: String, copyText: String? = nil) {
        self.label = label
        self.value = value
        self.copyText = copyText
    }
}

struct DrawingLineElevationStats: Equatable, Sendable {
    let totalDistanceMeters: Double
    let totalAscentMeters: Double
    let totalDescentMeters: Double
}

enum DrawingLineElevationFailureReason: Equatable, Sendable {
    case missingMap
    case missingRasterDemSource
    case majorityQueryFailure
    case noData
}

struct DrawingLineElevationProfileResult: Equatable, Sendable {
    let stats: DrawingLineElevationStats
    let profile: ElevationProfile?
    let partialFailureCount: Int
    let totalSampleCount: Int
    let failureReason: DrawingLineElevationFailureReason?
}

struct DrawingLineElevationSamplingConfig: Equatable, Sendable {
    let minimumSpacingMeters: Double
    let targetSampleCount: Int
    let maxProfileSamples: Int

    init(
        minimumSpacingMeters: Double = 10,
        targetSampleCount: Int = 10_000,
        maxProfileSamples: Int = defaultMaximumElevationProfileSamples
    ) {
        self.minimumSpacingMeters = minimumSpacingMeters
        self.targetSampleCount = targetSampleCount
        self.maxProfileSamples = maxProfileSamples
    }
}

struct LineElevationSamplePoint: Equatable, Sendable {
    let distanceMeters: Double
    let point: GeoPoint
}

struct PoiDistanceLocationFix: Equatable, Sendable {
    let latitude: Double
    let longitude: Double
    let provider: String?
    let hasAccuracy: Bool
    let accuracyMeters: Double
    let capturedAtUptimeSeconds: TimeInterval?

    init(
        latitude: Double,
        longitude: Double,
        provider: String?,
        hasAccuracy: Bool,
        accuracyMeters: Double,
        capturedAtUptimeSeconds: TimeInterval?
    ) {
        self.latitude = latitude
        self.longitude = longitude
        let trimmedProvider = provider?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.provider = (trimmedProvider?.isEmpty == false) ? trimmedProvider : nil
        self.hasAccuracy = hasAccuracy
        self.accuracyMeters = accuracyMeters
        self.capturedAtUptimeSeconds = capturedAtUptimeSeconds
    }

    init(_ location: MapCurrentLocation) {
        self.init(
            latitude: location.latitude,
            longitude: location.longitude,
            provider: location.sourceDescription,
            hasAccuracy: location.horizontalAccuracyMeters != nil,
            accuracyMeters: location.horizontalAccuracyMeters ?? .infinity,
            capturedAtUptimeSeconds: location.capturedAtUptimeSeconds
        )
    }

    func isFresh(nowUptimeSeconds: TimeInterval) -> Bool {
        MapLocationFreshnessPolicy.isFresh(
            locationProvider: provider,
            horizontalAccuracyMeters: hasAccuracy ? accuracyMeters : nil,
            capturedAtUptimeSeconds: capturedAtUptimeSeconds,
            nowUptimeSeconds: nowUptimeSeconds
        )
    }
}

struct SelectedPoiElevationUpdate: Equatable, Sendable {
    let drawingID: String
    let elevationMeters: Double?
}

func buildDrawingBasicStats(_ drawing: MapDrawing) -> [DrawingStatItem] {
    var stats = [DrawingStatItem(label: "Type", value: drawing.featureType.statsLabel)]
    if let pointCount = drawing.pointCountStat() {
        stats.append(pointCount)
    }
    if let measurement = drawing.measurementStat() {
        stats.append(measurement)
    }
    if let elevation = drawing.poiElevationStat() {
        stats.append(elevation)
    }
    if let coordinates = drawing.poiCoordinatesStat() {
        stats.append(coordinates)
    }
    return stats
}

func sampleLineElevationPoints(
    drawing: MapDrawing,
    samplingConfig: DrawingLineElevationSamplingConfig = DrawingLineElevationSamplingConfig()
) -> [LineElevationSamplePoint] {
    precondition(samplingConfig.targetSampleCount > 0, "targetSampleCount must be greater than 0.")
    precondition(samplingConfig.minimumSpacingMeters > 0, "minimumSpacingMeters must be greater than 0.")

    guard drawing.featureType == .line else {
        return []
    }

    let points = drawing.points
    guard points.count >= 2 else {
        return []
    }

    let segmentLengths = zip(points, points.dropFirst()).map(segmentDistanceMeters)
    let totalDistanceMeters = segmentLengths.reduce(0, +)
    if totalDistanceMeters <= 0 {
        return [
            LineElevationSamplePoint(distanceMeters: 0, point: points.first!),
            LineElevationSamplePoint(distanceMeters: 0, point: points.last!)
        ]
    }

    let spacingMeters = max(
        samplingConfig.minimumSpacingMeters,
        totalDistanceMeters / Double(samplingConfig.targetSampleCount)
    )
    let targetDistances = buildSampleDistanceList(
        totalDistanceMeters: totalDistanceMeters,
        spacingMeters: spacingMeters
    )

    var samples: [LineElevationSamplePoint] = []
    samples.reserveCapacity(targetDistances.count)

    var segmentIndex = 0
    var distanceAtSegmentStart = 0.0

    for targetDistance in targetDistances {
        while segmentIndex < segmentLengths.endIndex - 1,
              distanceAtSegmentStart + segmentLengths[segmentIndex] < targetDistance {
            distanceAtSegmentStart += segmentLengths[segmentIndex]
            segmentIndex += 1
        }

        let segmentStart = points[segmentIndex]
        let segmentEnd = points[segmentIndex + 1]
        let segmentLength = segmentLengths[segmentIndex]
        let distanceIntoSegment = max(0, targetDistance - distanceAtSegmentStart)
        let interpolationFraction = segmentLength <= 0 ? 0 : min(max(distanceIntoSegment / segmentLength, 0), 1)
        samples.append(
            LineElevationSamplePoint(
                distanceMeters: targetDistance,
                point: interpolateGeoPoint(
                    start: segmentStart,
                    end: segmentEnd,
                    fraction: interpolationFraction
                )
            )
        )
    }

    return samples
}

func buildDrawingLineElevationProfile(
    drawing: MapDrawing,
    queryElevationMeters: (GeoPoint) -> Double?,
    samplingConfig: DrawingLineElevationSamplingConfig = DrawingLineElevationSamplingConfig()
) -> DrawingLineElevationProfileResult {
    precondition(samplingConfig.maxProfileSamples >= 2, "maxProfileSamples must be at least 2.")

    let samplePoints = sampleLineElevationPoints(drawing: drawing, samplingConfig: samplingConfig)
    let totalDistanceMeters = drawing.measurements.lineDistanceMeters ?? samplePoints.last?.distanceMeters ?? 0
    guard !samplePoints.isEmpty else {
        return failedLineElevationProfileResult(
            totalDistanceMeters: totalDistanceMeters,
            partialFailureCount: 0,
            totalSampleCount: 0,
            failureReason: .noData
        )
    }

    var failedSampleCount = 0
    var validSamples: [ElevationProfileSample] = []
    validSamples.reserveCapacity(samplePoints.count)

    for samplePoint in samplePoints {
        if let elevationMeters = queryElevationMeters(samplePoint.point) {
            validSamples.append(
                ElevationProfileSample(
                    distanceMeters: samplePoint.distanceMeters,
                    elevationMeters: elevationMeters
                )
            )
        } else {
            failedSampleCount += 1
        }
    }

    let totalSampleCount = samplePoints.count
    if failedSampleCount > totalSampleCount / 2 {
        return failedLineElevationProfileResult(
            totalDistanceMeters: totalDistanceMeters,
            partialFailureCount: failedSampleCount,
            totalSampleCount: totalSampleCount,
            failureReason: .majorityQueryFailure
        )
    }

    guard validSamples.count >= 2 else {
        return failedLineElevationProfileResult(
            totalDistanceMeters: totalDistanceMeters,
            partialFailureCount: failedSampleCount,
            totalSampleCount: totalSampleCount,
            failureReason: .noData
        )
    }

    let elevationChange = calculateElevationChangeMeters(validSamples)
    return DrawingLineElevationProfileResult(
        stats: DrawingLineElevationStats(
            totalDistanceMeters: totalDistanceMeters,
            totalAscentMeters: elevationChange.ascentMeters,
            totalDescentMeters: elevationChange.descentMeters
        ),
        profile: ElevationProfile(
            samples: downsampleElevationProfileSamples(
                validSamples,
                maxSamples: samplingConfig.maxProfileSamples
            )
        ),
        partialFailureCount: failedSampleCount,
        totalSampleCount: totalSampleCount,
        failureReason: nil
    )
}

func resolveSelectedPoiDistanceDisplay(
    poiPoint: GeoPoint,
    currentUserLocation: PoiDistanceLocationFix?,
    fallbackLastKnownLocation: PoiDistanceLocationFix?,
    nowUptimeSeconds: TimeInterval
) -> String {
    let resolvedLocation = currentUserLocation.takeIf { $0.isFresh(nowUptimeSeconds: nowUptimeSeconds) }
        ?? fallbackLastKnownLocation.takeIf { $0.isFresh(nowUptimeSeconds: nowUptimeSeconds) }
    let distanceMeters = resolvedLocation.map {
        segmentDistanceMeters(
            GeoPoint(latitude: $0.latitude, longitude: $0.longitude),
            poiPoint
        )
    }
    return distanceMeters.map(formatMeasurementDistance) ?? "--"
}

func resolveSelectedPoiDistanceDisplay(
    poiPoint: GeoPoint,
    currentUserLocation: PoiDistanceLocationFix?,
    nowUptimeSeconds: TimeInterval,
    loadFallbackLastKnownLocation: @escaping @Sendable () async -> PoiDistanceLocationFix?
) async -> String {
    if currentUserLocation?.isFresh(nowUptimeSeconds: nowUptimeSeconds) == true {
        return resolveSelectedPoiDistanceDisplay(
            poiPoint: poiPoint,
            currentUserLocation: currentUserLocation,
            fallbackLastKnownLocation: nil,
            nowUptimeSeconds: nowUptimeSeconds
        )
    }

    let fallbackLastKnownLocation = await loadFallbackLastKnownLocation()
    return resolveSelectedPoiDistanceDisplay(
        poiPoint: poiPoint,
        currentUserLocation: currentUserLocation,
        fallbackLastKnownLocation: fallbackLastKnownLocation,
        nowUptimeSeconds: nowUptimeSeconds
    )
}

func resolveSelectedPoiElevationUpdate(
    selectedDrawing: MapDrawing?,
    queryElevationMeters: (GeoPoint) -> Double?
) -> SelectedPoiElevationUpdate? {
    guard let selectedDrawing,
          let poiPoint = selectedDrawing.selectedPoiPointOrNull() else {
        return nil
    }

    let elevationMeters = queryElevationMeters(poiPoint).flatMap { value in
        value.isFinite ? value : nil
    }
    return SelectedPoiElevationUpdate(drawingID: selectedDrawing.id, elevationMeters: elevationMeters)
}

extension DrawingFeatureType {
    var statsLabel: String {
        switch self {
        case .poi:
            "POI"
        case .line:
            "Line"
        case .polygon:
            "Polygon"
        case .rectangle:
            "Rectangle"
        case .ellipse:
            "Ellipse"
        }
    }
}

extension MapDrawing {
    func pointCountStat() -> DrawingStatItem? {
        switch featureType {
        case .line, .polygon:
            return DrawingStatItem(label: "Points", value: String(points.count))
        case .poi, .rectangle, .ellipse:
            return nil
        }
    }

    func measurementStat() -> DrawingStatItem? {
        switch featureType {
        case .poi:
            return nil
        case .line:
            return measurements.lineDistanceMeters.map {
                DrawingStatItem(label: "Distance", value: formatMeasurementDistance($0))
            }
        case .polygon, .rectangle, .ellipse:
            return measurements.perimeterMeters.map {
                DrawingStatItem(label: "Perimeter", value: formatMeasurementDistance($0))
            }
        }
    }

    func poiCoordinatesStat() -> DrawingStatItem? {
        guard featureType == .poi,
              let point = points.first else {
            return nil
        }

        let coordinates = String(
            format: "%.5f, %.5f",
            locale: Locale(identifier: "en_US_POSIX"),
            point.latitude,
            point.longitude
        )
        return DrawingStatItem(label: "Lat/Lng", value: coordinates, copyText: coordinates)
    }

    func poiElevationStat() -> DrawingStatItem? {
        guard featureType == .poi else {
            return nil
        }

        return DrawingStatItem(
            label: "Elevation",
            value: measurements.poiElevationMeters.map(formatMeasurementElevation) ?? "--"
        )
    }

    func selectedPoiPointOrNull() -> GeoPoint? {
        featureType == .poi ? points.first : nil
    }
}

private func failedLineElevationProfileResult(
    totalDistanceMeters: Double,
    partialFailureCount: Int,
    totalSampleCount: Int,
    failureReason: DrawingLineElevationFailureReason
) -> DrawingLineElevationProfileResult {
    DrawingLineElevationProfileResult(
        stats: DrawingLineElevationStats(
            totalDistanceMeters: totalDistanceMeters,
            totalAscentMeters: 0,
            totalDescentMeters: 0
        ),
        profile: nil,
        partialFailureCount: partialFailureCount,
        totalSampleCount: totalSampleCount,
        failureReason: failureReason
    )
}

private func buildSampleDistanceList(
    totalDistanceMeters: Double,
    spacingMeters: Double
) -> [Double] {
    var distances = [0.0]
    var nextDistance = spacingMeters
    while nextDistance < totalDistanceMeters {
        distances.append(nextDistance)
        nextDistance += spacingMeters
    }
    if distances.last != totalDistanceMeters {
        distances.append(totalDistanceMeters)
    }
    return distances
}

private func interpolateGeoPoint(
    start: GeoPoint,
    end: GeoPoint,
    fraction: Double
) -> GeoPoint {
    GeoPoint(
        latitude: start.latitude + ((end.latitude - start.latitude) * fraction),
        longitude: start.longitude + ((end.longitude - start.longitude) * fraction)
    )
}

private func calculateElevationChangeMeters(
    _ samples: [ElevationProfileSample]
) -> (ascentMeters: Double, descentMeters: Double) {
    zip(samples, samples.dropFirst()).reduce(into: (0.0, 0.0)) { partialResult, pair in
        let delta = pair.1.elevationMeters - pair.0.elevationMeters
        if delta > 0 {
            partialResult.0 += delta
        } else if delta < 0 {
            partialResult.1 += -delta
        }
    }
}

private extension Optional {
    func takeIf(_ predicate: (Wrapped) -> Bool) -> Wrapped? {
        guard let self, predicate(self) else {
            return nil
        }
        return self
    }
}
