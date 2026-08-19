import Foundation

struct RecordedRouteStats: Equatable, Sendable {
    let totalDistanceMeters: Double
    let totalAscentMeters: Double
    let totalDescentMeters: Double
    let averagePaceMillisecondsPerKilometer: Int64?
}

struct ElevationProfileSample: Equatable, Sendable {
    let distanceMeters: Double
    let elevationMeters: Double
}

struct ElevationProfile: Equatable, Sendable {
    let samples: [ElevationProfileSample]
}

let defaultMaximumElevationProfileSamples = 200

func calculateRecordedRouteStats(_ route: RecordedRoute) -> RecordedRouteStats {
    calculateRecordedRouteStats(
        points: route.points,
        recordedDurationMilliseconds: route.derivedDurationMilliseconds()
    )
}

func calculateRecordedRouteDistanceMeters(_ points: [RecordedTrackPoint]) -> Double {
    zip(points, points.dropFirst()).reduce(0) { partialResult, pair in
        partialResult + RecordingCapturePolicy.distanceMeters(from: pair.0, to: pair.1)
    }
}

func calculateRecordedRouteStats(
    points: [RecordedTrackPoint],
    recordedDurationMilliseconds: Int64?,
    minimumPaceDistanceMeters: Double = 0
) -> RecordedRouteStats {
    let totalDistanceMeters = calculateRecordedRouteDistanceMeters(points)
    let elevationChange = calculateRecordedRouteElevationChange(points)
    return RecordedRouteStats(
        totalDistanceMeters: totalDistanceMeters,
        totalAscentMeters: elevationChange.ascentMeters,
        totalDescentMeters: elevationChange.descentMeters,
        averagePaceMillisecondsPerKilometer: totalDistanceMeters >= minimumPaceDistanceMeters
            ? calculateAveragePaceMillisecondsPerKilometer(
                totalDistanceMeters: totalDistanceMeters,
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
    String(format: "%.0f m", locale: Locale(identifier: "en_US_POSIX"), elevationMeters)
}

func formatAveragePaceMillisecondsPerKilometer(_ averagePaceMillisecondsPerKilometer: Int64?) -> String {
    averagePaceMillisecondsPerKilometer.map(formatRecordedDurationMilliseconds) ?? "--:--"
}

func formatMeasurementDistance(_ meters: Double) -> String {
    if meters >= 1_000 {
        return String(format: "%.2f km", locale: Locale(identifier: "en_US_POSIX"), meters / 1_000)
    }
    return String(format: "%.0f m", locale: Locale(identifier: "en_US_POSIX"), meters)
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

private func calculateRecordedRouteElevationChange(_ points: [RecordedTrackPoint]) -> (ascentMeters: Double, descentMeters: Double) {
    zip(points, points.dropFirst()).reduce(into: (0.0, 0.0)) { partialResult, pair in
        guard let startElevation = pair.0.elevationMeters,
              let endElevation = pair.1.elevationMeters else {
            return
        }
        let delta = endElevation - startElevation
        if delta > 0 {
            partialResult.0 += delta
        } else if delta < 0 {
            partialResult.1 += -delta
        }
    }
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
