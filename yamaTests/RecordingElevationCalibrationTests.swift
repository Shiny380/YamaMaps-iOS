import CoreLocation
import Foundation
import Testing
@testable import yama

struct RecordingElevationCalibrationTests {
    @Test func demIsBaselineUnlessAccurateGPSDiffersByMoreThanTwentyMeters() {
        let demCalibration = resolveRecordingElevationCalibration(
            demElevationMeters: 1_000,
            gpsElevationMeters: 1_015,
            gpsVerticalAccuracyMeters: 5,
            firstBarometricRelativeAltitudeMeters: 2
        )
        #expect(demCalibration?.source == .dem)
        #expect(demCalibration?.baselineElevationMeters == 1_000)

        let gpsCalibration = resolveRecordingElevationCalibration(
            demElevationMeters: 1_000,
            gpsElevationMeters: 1_021,
            gpsVerticalAccuracyMeters: 10,
            firstBarometricRelativeAltitudeMeters: 2
        )
        #expect(gpsCalibration?.source == .gps)
        #expect(gpsCalibration?.baselineElevationMeters == 1_021)
    }

    @Test func demRemainsBaselineWhenGPSIsInaccurateAndGPSFallbackRequiresAccurateFix() {
        let inaccurateGPSCalibration = resolveRecordingElevationCalibration(
            demElevationMeters: 1_000,
            gpsElevationMeters: 1_050,
            gpsVerticalAccuracyMeters: 11,
            firstBarometricRelativeAltitudeMeters: 2
        )
        #expect(inaccurateGPSCalibration?.source == .dem)

        #expect(resolveRecordingElevationCalibration(
            demElevationMeters: nil,
            gpsElevationMeters: 750,
            gpsVerticalAccuracyMeters: 11,
            firstBarometricRelativeAltitudeMeters: 2
        ) == nil)

        let fallbackCalibration = resolveRecordingElevationCalibration(
            demElevationMeters: nil,
            gpsElevationMeters: 750,
            gpsVerticalAccuracyMeters: 10,
            firstBarometricRelativeAltitudeMeters: 2
        )
        #expect(fallbackCalibration?.source == .gps)
        #expect(fallbackCalibration?.baselineElevationMeters == 750)
        #expect(resolveRecordingElevationCalibration(
            demElevationMeters: nil,
            gpsElevationMeters: nil,
            gpsVerticalAccuracyMeters: nil,
            firstBarometricRelativeAltitudeMeters: 2
        ) == nil)
    }

    @Test func mapCurrentLocationPreservesValidVerticalAccuracy() {
        let location = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: -36, longitude: 148),
            altitude: 1_000,
            horizontalAccuracy: 5,
            verticalAccuracy: 7,
            timestamp: Date(timeIntervalSince1970: 1)
        )

        let currentLocation = MapCurrentLocation(
            location: location,
            capturedAtUptimeSeconds: 1
        )

        #expect(currentLocation.altitudeMeters == 1_000)
        #expect(currentLocation.verticalAccuracyMeters == 7)
    }

    @Test func calibrationConvertsRelativeAltitudeToAbsoluteElevation() {
        let calibration = RecordingElevationCalibration(
            source: .dem,
            baselineElevationMeters: 1_200,
            firstBarometricRelativeAltitudeMeters: 5
        )

        #expect(calibration.elevationMeters(forBarometricRelativeAltitudeMeters: 5) == 1_200)
        #expect(calibration.elevationMeters(forBarometricRelativeAltitudeMeters: 8.5) == 1_203.5)
        #expect(calibration.elevationMeters(forBarometricRelativeAltitudeMeters: nil) == nil)
    }

    @MainActor
    @Test func sessionBackfillsBarometricPointsWhenCalibrationFreezes() {
        let session = RecordingSessionStore()
        session.start(nowElapsedRealtimeMilliseconds: 1)
        session.appendPoint(RecordedTrackPoint(
            latitude: -36,
            longitude: 148,
            timeEpochMilliseconds: 1,
            elevationMeters: 900,
            barometricRelativeAltitudeMeters: 4
        ))
        session.appendPoint(RecordedTrackPoint(
            latitude: -36,
            longitude: 148.001,
            timeEpochMilliseconds: 2_000,
            elevationMeters: 950,
            barometricRelativeAltitudeMeters: 7
        ))
        session.appendPoint(RecordedTrackPoint(
            latitude: -36,
            longitude: 148.002,
            timeEpochMilliseconds: 3_000,
            elevationMeters: 950
        ))

        session.applyElevationCalibration(RecordingElevationCalibration(
            source: .dem,
            baselineElevationMeters: 1_000,
            firstBarometricRelativeAltitudeMeters: 4
        ))

        let snapshot = session.currentSnapshot()
        #expect(snapshot.elevationCalibration?.source == .dem)
        #expect(snapshot.points.map(\.elevationMeters) == [1_000, 1_003, nil])
    }

    @Test func gpxWritesAbsoluteElevationAndOmitsUnavailableElevation() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let fileURL = try repository.saveRoute(
            userID: "user",
            route: RecordedRoute(
                name: "Elevation",
                exportedAtEpochMilliseconds: 1,
                recordedDurationMilliseconds: 1,
                points: [
                    RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1, elevationMeters: 1_000),
                    RecordedTrackPoint(latitude: -36, longitude: 148.001, timeEpochMilliseconds: 2)
                ]
            ),
            requestedFileName: "elevation"
        )

        let contents = try String(contentsOf: fileURL, encoding: .utf8)
        #expect(contents.contains("<ele>1000.0</ele>"))
        #expect(contents.components(separatedBy: "<ele>").count == 2)
    }
}
