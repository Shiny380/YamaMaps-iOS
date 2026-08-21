import Foundation

struct RecordedRouteStats: Equatable, Sendable {
    let totalDistanceMeters: Double
    let totalAscentMeters: Double
    let totalDescentMeters: Double
    let averagePaceMillisecondsPerKilometer: Int64?
}

struct RecordingRouteTotals: Equatable, Sendable, Codable {
    let totalDistanceMeters: Double
    let totalAscentMeters: Double
    let totalDescentMeters: Double

    init(
        totalDistanceMeters: Double = 0,
        totalAscentMeters: Double = 0,
        totalDescentMeters: Double = 0
    ) {
        self.totalDistanceMeters = max(0, totalDistanceMeters)
        self.totalAscentMeters = max(0, totalAscentMeters)
        self.totalDescentMeters = max(0, totalDescentMeters)
    }

    func addingSegment(
        from start: RecordedTrackPoint?,
        to end: RecordedTrackPoint,
        elevationDelta: Double
    ) -> RecordingRouteTotals {
        guard let start else {
            return self
        }

        return RecordingRouteTotals(
            totalDistanceMeters: totalDistanceMeters + RecordingCapturePolicy.distanceMeters(
                from: start,
                to: end
            ),
            totalAscentMeters: totalAscentMeters + max(0.0, elevationDelta),
            totalDescentMeters: totalDescentMeters + max(0.0, -elevationDelta)
        )
    }
}

struct LiveRecordingStats: Equatable, Sendable {
    let recordedDurationMilliseconds: Int64
    let routeStats: RecordedRouteStats?
}

struct ElevationProfileSample: Equatable, Sendable {
    let distanceMeters: Double
    let elevationMeters: Double
}

struct ElevationProfile: Equatable, Sendable {
    let samples: [ElevationProfileSample]
}

let defaultMaximumElevationProfileSamples = 200
private let elevationExcursionThresholdMeters = 2.0

func calculateRecordedRouteStats(_ route: RecordedRoute) -> RecordedRouteStats {
    calculateRecordedRouteStats(
        points: route.points,
        recordedDurationMilliseconds: route.derivedDurationMilliseconds()
    )
}

struct ElevationExcursionAccumulator: Equatable, Sendable {
    private enum Direction: Equatable, Sendable {
        case ascending
        case descending
    }

    private var direction: Direction?
    private var extremumMeters: Double?

    init() {}

    init(points: [RecordedTrackPoint]) {
        self.init()
        for point in points {
            _ = add(point.elevationMeters)
        }
    }

    mutating func add(_ elevationMeters: Double?) -> Double {
        guard let elevationMeters, elevationMeters.isFinite else {
            return 0
        }
        guard let extremumMeters else {
            self.extremumMeters = elevationMeters
            return 0
        }

        switch direction {
        case nil:
            return startExcursion(elevationMeters, from: extremumMeters)
        case .ascending:
            return continueAscending(elevationMeters, from: extremumMeters)
        case .descending:
            return continueDescending(elevationMeters, from: extremumMeters)
        }
    }

    private mutating func startExcursion(_ elevationMeters: Double, from extremumMeters: Double) -> Double {
        let delta = elevationMeters - extremumMeters
        guard abs(delta) >= elevationExcursionThresholdMeters else {
            return 0
        }
        direction = delta > 0 ? .ascending : .descending
        self.extremumMeters = elevationMeters
        return delta
    }

    private mutating func continueAscending(_ elevationMeters: Double, from extremumMeters: Double) -> Double {
        if elevationMeters > extremumMeters {
            self.extremumMeters = elevationMeters
            return elevationMeters - extremumMeters
        }
        guard extremumMeters - elevationMeters >= elevationExcursionThresholdMeters else {
            return 0
        }
        direction = .descending
        self.extremumMeters = elevationMeters
        return elevationMeters - extremumMeters
    }

    private mutating func continueDescending(_ elevationMeters: Double, from extremumMeters: Double) -> Double {
        if elevationMeters < extremumMeters {
            self.extremumMeters = elevationMeters
            return elevationMeters - extremumMeters
        }
        guard elevationMeters - extremumMeters >= elevationExcursionThresholdMeters else {
            return 0
        }
        direction = .ascending
        self.extremumMeters = elevationMeters
        return elevationMeters - extremumMeters
    }
}

func calculateRecordedRouteTotals(_ points: [RecordedTrackPoint]) -> RecordingRouteTotals {
    var totals = RecordingRouteTotals()
    var previousPoint: RecordedTrackPoint?
    var elevationAccumulator = ElevationExcursionAccumulator()

    for point in points {
        totals = totals.addingSegment(
            from: previousPoint,
            to: point,
            elevationDelta: elevationAccumulator.add(point.elevationMeters)
        )
        previousPoint = point
    }

    return totals
}

func calculateRecordedRouteDistanceMeters(_ points: [RecordedTrackPoint]) -> Double {
    zip(points, points.dropFirst()).reduce(0) { distanceMeters, segment in
        distanceMeters + RecordingCapturePolicy.distanceMeters(from: segment.0, to: segment.1)
    }
}

func calculateLiveRecordingStats(
    hasRecordedPoints: Bool,
    routeTotals: RecordingRouteTotals,
    recordedDurationMilliseconds: Int64
) -> LiveRecordingStats {
    let routeStats = hasRecordedPoints
        ? recordedRouteStats(
            routeTotals: routeTotals,
            recordedDurationMilliseconds: recordedDurationMilliseconds,
            minimumPaceDistanceMeters: RecordingCapturePolicy.minimumLivePaceDistanceMeters
        )
        : nil
    return LiveRecordingStats(
        recordedDurationMilliseconds: recordedDurationMilliseconds,
        routeStats: routeStats
    )
}

func calculateRecordedRouteStats(
    points: [RecordedTrackPoint],
    recordedDurationMilliseconds: Int64?,
    minimumPaceDistanceMeters: Double = 0
) -> RecordedRouteStats {
    recordedRouteStats(
        routeTotals: calculateRecordedRouteTotals(points),
        recordedDurationMilliseconds: recordedDurationMilliseconds,
        minimumPaceDistanceMeters: minimumPaceDistanceMeters
    )
}

private func recordedRouteStats(
    routeTotals: RecordingRouteTotals,
    recordedDurationMilliseconds: Int64?,
    minimumPaceDistanceMeters: Double
) -> RecordedRouteStats {
    RecordedRouteStats(
        totalDistanceMeters: routeTotals.totalDistanceMeters,
        totalAscentMeters: routeTotals.totalAscentMeters,
        totalDescentMeters: routeTotals.totalDescentMeters,
        averagePaceMillisecondsPerKilometer: routeTotals.totalDistanceMeters >= minimumPaceDistanceMeters
            ? calculateAveragePaceMillisecondsPerKilometer(
                totalDistanceMeters: routeTotals.totalDistanceMeters,
                recordedDurationMilliseconds: recordedDurationMilliseconds
            )
            : nil
    )
}

func formatRecordedDurationMilliseconds(_ durationMilliseconds: Int64) -> String {
    let totalSeconds = max(0, durationMilliseconds) / 1_000
    let hours = totalSeconds / 3_600
    let minutes = (totalSeconds % 3_600) / 60
    let seconds = totalSeconds % 60

    if hours > 0 {
        return String(format: "%d:%02d:%02d", locale: Locale(identifier: "en_US_POSIX"), hours, minutes, seconds)
    }
    return String(format: "%02d:%02d", locale: Locale(identifier: "en_US_POSIX"), minutes, seconds)
}

func formatSavedRouteDurationMilliseconds(_ durationMilliseconds: Int64?) -> String {
    durationMilliseconds.map(formatRecordedDurationMilliseconds) ?? "--:--"
}

func formatRecordedRouteDistance(_ points: [RecordedTrackPoint]) -> String {
    formatMeasurementDistance(calculateRecordedRouteDistanceMeters(points))
}

func formatRecordedRouteElevationMeters(_ elevationMeters: Double) -> String {
    formatCompactMeasurement(elevationMeters)
}

func formatAveragePaceMillisecondsPerKilometer(_ averagePaceMillisecondsPerKilometer: Int64?) -> String {
    averagePaceMillisecondsPerKilometer.map(formatRecordedDurationMilliseconds) ?? "--:--"
}

func formatMeasurementDistance(_ meters: Double) -> String {
    formatCompactMeasurement(meters)
}

private func formatCompactMeasurement(_ meters: Double) -> String {
    let locale = Locale(identifier: "en_US_POSIX")
    if meters >= 1_000 {
        let kilometers = meters / 1_000
        let format = kilometers < 10 ? "%.2fkm" : "%.1fkm"
        return String(format: format, locale: locale, kilometers)
    }
    return String(format: "%.0fm", locale: locale, meters)
}

extension RecordedRoute {
    func derivedStartTimeEpochMilliseconds() -> Int64? {
        deriveRecordedRouteStartTimeEpochMilliseconds(points)
    }

    func derivedDurationMilliseconds(allowZeroDuration: Bool = false) -> Int64? {
        deriveRecordedRouteDurationMilliseconds(
            points,
            allowZeroDuration: allowZeroDuration
        )
    }

    func derivedBounds() -> RegionBounds? {
        deriveRecordedRouteBounds(points)
    }
}

func deriveRecordedRouteStartTimeEpochMilliseconds(_ points: [RecordedTrackPoint]) -> Int64? {
    points.first(where: hasValidTrackTime)?.timeEpochMilliseconds
}

func deriveRecordedRouteDurationMilliseconds(
    _ points: [RecordedTrackPoint],
    allowZeroDuration: Bool = false
) -> Int64? {
    let validTimes = points.map(\.timeEpochMilliseconds).filter(isValidTrackTime)
    guard validTimes.count >= 2,
          let minimum = validTimes.min(),
          let maximum = validTimes.max() else {
        return nil
    }

    let duration = maximum - minimum
    guard duration >= 0 else {
        return nil
    }
    if duration == 0, !allowZeroDuration {
        return nil
    }
    return duration
}

func deriveRecordedRouteBounds(_ points: [RecordedTrackPoint]) -> RegionBounds? {
    guard !points.isEmpty,
          points.allSatisfy({ $0.latitude.isFinite && $0.longitude.isFinite }) else {
        return nil
    }

    return RegionBounds(
        north: points.map(\.latitude).max() ?? 0,
        east: points.map(\.longitude).max() ?? 0,
        south: points.map(\.latitude).min() ?? 0,
        west: points.map(\.longitude).min() ?? 0
    )
}

func deriveRecordedRouteElevationProfile(
    _ points: [RecordedTrackPoint],
    maxSamples: Int = defaultMaximumElevationProfileSamples
) -> ElevationProfile? {
    precondition(maxSamples >= 2, "maxSamples must be at least 2")

    guard points.count >= 2 else {
        return nil
    }

    var cumulativeDistanceMeters = 0.0
    var previousPoint: RecordedTrackPoint?
    var samples: [ElevationProfileSample] = []

    for point in points {
        if let previousPoint {
            cumulativeDistanceMeters += RecordingCapturePolicy.distanceMeters(from: previousPoint, to: point)
        }
        if let elevationMeters = point.elevationMeters {
            samples.append(
                ElevationProfileSample(
                    distanceMeters: cumulativeDistanceMeters,
                    elevationMeters: elevationMeters
                )
            )
        }
        previousPoint = point
    }

    guard samples.count >= 2 else {
        return nil
    }

    return ElevationProfile(samples: downsampleElevationProfileSamples(samples, maxSamples: maxSamples))
}

func downsampleElevationProfileSamples(
    _ samples: [ElevationProfileSample],
    maxSamples: Int
) -> [ElevationProfileSample] {
    precondition(maxSamples >= 2, "maxSamples must be at least 2")

    guard samples.count > maxSamples else {
        return samples
    }

    let lastIndex = samples.count - 1
    let step = Double(lastIndex) / Double(maxSamples - 1)
    var selectedIndices: Set<Int> = [0, lastIndex]
    if maxSamples > 2 {
        for sampleIndex in 1..<(maxSamples - 1) {
            selectedIndices.insert(Int(Double(sampleIndex) * step))
        }
    }

    return selectedIndices.sorted().map { samples[$0] }
}

private func calculateAveragePaceMillisecondsPerKilometer(
    totalDistanceMeters: Double,
    recordedDurationMilliseconds: Int64?
) -> Int64? {
    guard let recordedDurationMilliseconds,
          totalDistanceMeters > 0 else {
        return nil
    }
    let distanceKilometers = totalDistanceMeters / 1_000
    return max(0, Int64(Double(recordedDurationMilliseconds) / distanceKilometers))
}

private func hasValidTrackTime(_ point: RecordedTrackPoint) -> Bool {
    isValidTrackTime(point.timeEpochMilliseconds)
}

private func isValidTrackTime(_ timeEpochMilliseconds: Int64) -> Bool {
    timeEpochMilliseconds > 0
}
