import Foundation

enum RecordingElevationBaselineSource: String, Equatable, Sendable, Codable {
    case dem
    case gps
}

struct RecordingElevationCalibration: Equatable, Sendable, Codable {
    let source: RecordingElevationBaselineSource
    let baselineElevationMeters: Double
    let firstBarometricRelativeAltitudeMeters: Double

    init(
        source: RecordingElevationBaselineSource,
        baselineElevationMeters: Double,
        firstBarometricRelativeAltitudeMeters: Double
    ) {
        self.source = source
        self.baselineElevationMeters = baselineElevationMeters
        self.firstBarometricRelativeAltitudeMeters = firstBarometricRelativeAltitudeMeters
    }

    func elevationMeters(forBarometricRelativeAltitudeMeters relativeAltitudeMeters: Double?) -> Double? {
        guard let relativeAltitudeMeters, relativeAltitudeMeters.isFinite else {
            return nil
        }
        return baselineElevationMeters + relativeAltitudeMeters - firstBarometricRelativeAltitudeMeters
    }
}

func resolveRecordingElevationCalibration(
    demElevationMeters: Double?,
    gpsElevationMeters: Double?,
    gpsVerticalAccuracyMeters: Double?,
    firstBarometricRelativeAltitudeMeters: Double,
    maximumDEMGPSDifferenceMeters: Double = 20,
    maximumGPSVerticalAccuracyMeters: Double = 10
) -> RecordingElevationCalibration? {
    guard firstBarometricRelativeAltitudeMeters.isFinite else {
        return nil
    }

    let demElevationMeters = demElevationMeters.flatMap { $0.isFinite ? $0 : nil }
    let gpsElevationMeters = gpsElevationMeters.flatMap { $0.isFinite ? $0 : nil }
    let hasAccurateGPS = gpsVerticalAccuracyMeters.map {
        $0.isFinite && $0 >= 0 && $0 <= maximumGPSVerticalAccuracyMeters
    } ?? false

    switch (demElevationMeters, gpsElevationMeters) {
    case let (dem?, gps?) where abs(dem - gps) > maximumDEMGPSDifferenceMeters && hasAccurateGPS:
        return RecordingElevationCalibration(
            source: .gps,
            baselineElevationMeters: gps,
            firstBarometricRelativeAltitudeMeters: firstBarometricRelativeAltitudeMeters
        )
    case let (dem?, _):
        return RecordingElevationCalibration(
            source: .dem,
            baselineElevationMeters: dem,
            firstBarometricRelativeAltitudeMeters: firstBarometricRelativeAltitudeMeters
        )
    case let (nil, gps?) where hasAccurateGPS:
        return RecordingElevationCalibration(
            source: .gps,
            baselineElevationMeters: gps,
            firstBarometricRelativeAltitudeMeters: firstBarometricRelativeAltitudeMeters
        )
    case (nil, _):
        return nil
    }
}
