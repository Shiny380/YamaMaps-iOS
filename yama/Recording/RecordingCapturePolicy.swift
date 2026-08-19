import Foundation

enum RecordingCapturePolicy {
    private static let earthRadiusMeters = 6_371_000.0
    static let maximumHorizontalAccuracyMeters = 100.0
    static let minimumPointIntervalMilliseconds: Int64 = 1_000
    static let minimumPointDistanceMeters = 3.0
    static let minimumLivePaceDistanceMeters = 50.0
    static let maximumPointAgeMilliseconds: Int64 = 15_000

    static func shouldRecordPoint(
        previousPoint: RecordedTrackPoint?,
        candidatePoint: RecordedTrackPoint,
        nowEpochMilliseconds: Int64
    ) -> Bool {
        guard candidatePoint.latitude.isFinite,
              candidatePoint.longitude.isFinite else {
            return false
        }
        guard candidatePoint.timeEpochMilliseconds > 0 else {
            return false
        }
        guard candidatePoint.timeEpochMilliseconds >= nowEpochMilliseconds - maximumPointAgeMilliseconds else {
            return false
        }
        if let accuracy = candidatePoint.horizontalAccuracyMeters,
           (!accuracy.isFinite || accuracy < 0 || accuracy > maximumHorizontalAccuracyMeters) {
            return false
        }
        guard let previousPoint else {
            return true
        }

        let timeDeltaMilliseconds = candidatePoint.timeEpochMilliseconds - previousPoint.timeEpochMilliseconds
        guard timeDeltaMilliseconds > 0 else {
            return false
        }

        let distance = distanceMeters(from: previousPoint, to: candidatePoint)
        if distance < minimumPointDistanceMeters,
           timeDeltaMilliseconds < minimumPointIntervalMilliseconds {
            return false
        }

        return true
    }

    static func distanceMeters(
        from start: RecordedTrackPoint,
        to end: RecordedTrackPoint
    ) -> Double {
        let dLat = (end.latitude - start.latitude).degreesToRadians
        let dLon = (end.longitude - start.longitude).degreesToRadians
        let startLat = start.latitude.degreesToRadians
        let endLat = end.latitude.degreesToRadians

        let a = pow(sin(dLat / 2), 2) +
            cos(startLat) * cos(endLat) * pow(sin(dLon / 2), 2)
        let c = 2 * asin(sqrt(min(max(a, 0), 1)))
        return earthRadiusMeters * c
    }
}

private extension Double {
    var degreesToRadians: Double {
        self * .pi / 180
    }
}
