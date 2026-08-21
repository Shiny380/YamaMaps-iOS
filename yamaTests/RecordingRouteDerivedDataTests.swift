import Foundation
import Testing
@testable import yama

struct RecordingRouteDerivedDataTests {
    @Test func calculateRecordedRouteDistanceMetersReturnsZeroForEmptyAndSinglePoint() {
        #expect(calculateRecordedRouteDistanceMeters([]) == 0)
        #expect(
            calculateRecordedRouteDistanceMeters([
                RecordedTrackPoint(
                    latitude: -36,
                    longitude: 148,
                    timeEpochMilliseconds: 1_710_000_000_000
                )
            ]) == 0
        )
    }

    @Test func calculateLiveRecordingStatsKeepsDurationWithoutRouteStatsBeforeFirstPoint() {
        let liveStats = calculateLiveRecordingStats(
            hasRecordedPoints: false,
            routeTotals: RecordingRouteTotals(),
            recordedDurationMilliseconds: 1_000
        )

        #expect(liveStats.recordedDurationMilliseconds == 1_000)
        #expect(liveStats.routeStats == nil)
    }

    @Test func calculateLiveRecordingStatsBuildsAllRouteStatsTogether() {
        let liveStats = calculateLiveRecordingStats(
            hasRecordedPoints: true,
            routeTotals: calculateRecordedRouteTotals(routePoints),
            recordedDurationMilliseconds: 300_000
        )

        #expect(liveStats.recordedDurationMilliseconds == 300_000)
        #expect((liveStats.routeStats?.totalDistanceMeters ?? 0) > RecordingCapturePolicy.minimumLivePaceDistanceMeters)
        #expect(liveStats.routeStats?.averagePaceMillisecondsPerKilometer != nil)
    }

    @Test func calculateLiveRecordingStatsHidesPaceBelowMinimumDistance() {
        let liveStats = calculateLiveRecordingStats(
            hasRecordedPoints: true,
            routeTotals: RecordingRouteTotals(totalDistanceMeters: 10),
            recordedDurationMilliseconds: 60_000
        )

        #expect(liveStats.routeStats?.averagePaceMillisecondsPerKilometer == nil)
    }

    @Test func calculateRecordedRouteStatsSumsAscentAndDescent() {
        let stats = calculateRecordedRouteStats(
            points: [
                RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1, elevationMeters: 100),
                RecordedTrackPoint(latitude: -36.0001, longitude: 148.0001, timeEpochMilliseconds: 2, elevationMeters: 112),
                RecordedTrackPoint(latitude: -36.0002, longitude: 148.0002, timeEpochMilliseconds: 3, elevationMeters: 107.5),
                RecordedTrackPoint(latitude: -36.0003, longitude: 148.0003, timeEpochMilliseconds: 4, elevationMeters: 121)
            ],
            recordedDurationMilliseconds: 900_000
        )

        #expect(stats.totalAscentMeters == 25.5)
        #expect(stats.totalDescentMeters == 4.5)
    }

    @Test func elevationTotalsUseRawTwoMeterExcursionHysteresis() {
        let totals = calculateRecordedRouteTotals([
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1, elevationMeters: 100.4),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 2, elevationMeters: 101.9),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 3, elevationMeters: 102.5),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 4, elevationMeters: 101.0),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 5, elevationMeters: 100.2)
        ])

        #expect(abs(totals.totalAscentMeters - 2.1) < 0.0001)
        #expect(abs(totals.totalDescentMeters - 2.3) < 0.0001)
    }

    @Test func elevationTotalsTrackNewExtremaDuringExcursion() {
        let totals = calculateRecordedRouteTotals([
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1, elevationMeters: 100),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 2, elevationMeters: 102.1),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 3, elevationMeters: 103.9),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 4, elevationMeters: 102.5),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 5, elevationMeters: 101.9)
        ])

        #expect(abs(totals.totalAscentMeters - 3.9) < 0.0001)
        #expect(totals.totalDescentMeters == 2)
    }

    @Test func elevationTotalsKeepReferenceAcrossMissingElevations() {
        let totals = calculateRecordedRouteTotals([
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1, elevationMeters: 100),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 2),
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 3, elevationMeters: 102)
        ])

        #expect(totals.totalAscentMeters == 2)
        #expect(totals.totalDescentMeters == 0)
    }

    @Test func calculateRecordedRouteStatsDerivesAveragePace() {
        let stats = calculateRecordedRouteStats(
            points: routePoints,
            recordedDurationMilliseconds: 300_000
        )

        let pace = stats.averagePaceMillisecondsPerKilometer ?? 0
        #expect(pace >= 299_000)
        #expect(pace <= 301_000)
    }

    @Test func calculateRecordedRouteStatsHidesPaceBelowMinimumDistance() {
        let stats = calculateRecordedRouteStats(
            points: [
                RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1),
                RecordedTrackPoint(latitude: -36.0001, longitude: 148, timeEpochMilliseconds: 2)
            ],
            recordedDurationMilliseconds: 60_000,
            minimumPaceDistanceMeters: RecordingCapturePolicy.minimumLivePaceDistanceMeters
        )

        #expect(stats.totalDistanceMeters < RecordingCapturePolicy.minimumLivePaceDistanceMeters)
        #expect(stats.averagePaceMillisecondsPerKilometer == nil)
    }

    @Test func derivedDurationAndStartTimeIgnoreInvalidTimes() {
        let route = RecordedRoute(
            name: "Import",
            exportedAtEpochMilliseconds: 1_710_000_500_000,
            recordedDurationMilliseconds: nil,
            points: [
                RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 0),
                RecordedTrackPoint(latitude: -35.9, longitude: 148.1, timeEpochMilliseconds: 1_710_000_100_000),
                RecordedTrackPoint(latitude: -35.8, longitude: 148.2, timeEpochMilliseconds: 1_710_000_050_000)
            ]
        )

        #expect(route.derivedStartTimeEpochMilliseconds() == 1_710_000_100_000)
        #expect(route.derivedDurationMilliseconds() == 50_000)
    }

    @Test func deriveRecordedRouteElevationProfileReturnsNilWithoutTwoElevationSamples() {
        let profile = deriveRecordedRouteElevationProfile([
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1),
            RecordedTrackPoint(latitude: -35.9, longitude: 148.1, timeEpochMilliseconds: 2, elevationMeters: 112)
        ])

        #expect(profile == nil)
    }

    @Test func formattersUseCompactMeasurementPrecision() {
        #expect(formatSavedRouteDurationMilliseconds(nil) == "--:--")
        #expect(formatSavedRouteDurationMilliseconds(125_000) == "02:05")
        #expect(formatAveragePaceMillisecondsPerKilometer(330_000) == "05:30")
        #expect(formatMeasurementDistance(123) == "123m")
        #expect(formatMeasurementDistance(1_234) == "1.23km")
        #expect(formatMeasurementDistance(10_000) == "10.0km")
        #expect(formatMeasurementDistance(12_345) == "12.3km")
        #expect(formatRecordedRouteElevationMeters(999) == "999m")
        #expect(formatRecordedRouteElevationMeters(1_234) == "1.23km")
    }

    private var routePoints: [RecordedTrackPoint] {
        [
            RecordedTrackPoint(latitude: -36, longitude: 148, timeEpochMilliseconds: 1_710_000_000_000),
            RecordedTrackPoint(latitude: -35.99101688825, longitude: 148, timeEpochMilliseconds: 1_710_000_300_000)
        ]
    }
}
