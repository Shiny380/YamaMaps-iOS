import Foundation
import Testing
@testable import yama

struct DrawingSelectedStatsTests {
    private let toleranceMeters = 0.75
    private let origin = GeoPoint(latitude: 0, longitude: 0)

    @Test func lineShorterThanSpacingStillSamplesStartAndEnd() {
        let end = offsetPoint(origin, eastMeters: 5)
        let drawing = lineDrawing(origin, end)

        let samples = sampleLineElevationPoints(drawing: drawing)

        #expect(samples.count == 2)
        #expect(abs(samples.first!.distanceMeters - 0) < toleranceMeters)
        #expect(abs(samples.last!.distanceMeters - 5) < toleranceMeters)
        #expect(samples.first!.point == origin)
        #expect(samples.last!.point == end)
    }

    @Test func adaptiveSpacingGrowsForLongLines() {
        let end = offsetPoint(origin, eastMeters: 200_000)
        let drawing = lineDrawing(origin, end)

        let samples = sampleLineElevationPoints(drawing: drawing)

        #expect(samples.count > 2)
        #expect(abs(samples[1].distanceMeters - 20) < toleranceMeters)
    }

    @Test func interpolationAcrossMultipleSegmentsKeepsMonotonicDistance() {
        let elbow = offsetPoint(origin, eastMeters: 100)
        let end = offsetPoint(elbow, northMeters: 100)
        let drawing = lineDrawing(origin, elbow, end)

        let samples = sampleLineElevationPoints(
            drawing: drawing,
            samplingConfig: DrawingLineElevationSamplingConfig(
                minimumSpacingMeters: 10,
                targetSampleCount: 1_000
            )
        )

        #expect(zip(samples, samples.dropFirst()).allSatisfy { $1.distanceMeters >= $0.distanceMeters })
        let sampleAt150 = try! #require(samples.first { abs($0.distanceMeters - 150) < toleranceMeters })
        #expect(abs(segmentDistanceMeters(elbow, sampleAt150.point) - 50) < toleranceMeters)
        #expect(abs(samples.last!.distanceMeters - 200) < toleranceMeters)
    }

    @Test func minorityFailuresStillReturnUsableProfileWhenTwoValidSamplesRemain() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 20))
        let middle = offsetPoint(origin, eastMeters: 10)

        let result = buildDrawingLineElevationProfile(
            drawing: drawing,
            queryElevationMeters: { samplePoint in
                if samplePoint.longitude == self.origin.longitude {
                    return 100
                }
                if segmentDistanceMeters(samplePoint, middle) < 0.5 {
                    return nil
                }
                return 110
            },
            samplingConfig: DrawingLineElevationSamplingConfig(
                minimumSpacingMeters: 10,
                targetSampleCount: 1_000
            )
        )

        #expect(result.failureReason == nil)
        #expect(result.profile != nil)
        #expect(result.partialFailureCount == 1)
        #expect(result.totalSampleCount == 3)
        #expect(result.profile?.samples.count == 2)
    }

    @Test func majorityFailuresReturnExplicitErrorOutcome() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 20))

        let result = buildDrawingLineElevationProfile(
            drawing: drawing,
            queryElevationMeters: { samplePoint in
                samplePoint.longitude == self.origin.longitude ? 100 : nil
            },
            samplingConfig: DrawingLineElevationSamplingConfig(
                minimumSpacingMeters: 10,
                targetSampleCount: 1_000
            )
        )

        #expect(result.failureReason == .majorityQueryFailure)
        #expect(result.profile == nil)
    }

    @Test func fewerThanTwoValidSamplesReturnNoDataWhenFailuresNotMajority() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 5))

        let result = buildDrawingLineElevationProfile(
            drawing: drawing,
            queryElevationMeters: { samplePoint in
                samplePoint.longitude == self.origin.longitude ? 100 : nil
            }
        )

        #expect(result.failureReason == .noData)
        #expect(result.profile == nil)
        #expect(result.partialFailureCount == 1)
        #expect(result.totalSampleCount == 2)
    }

    @Test func ascentAndDescentAreComputedFromSampledElevations() {
        let drawing = lineDrawing(origin, offsetPoint(origin, eastMeters: 30))

        let result = buildDrawingLineElevationProfile(
            drawing: drawing,
            queryElevationMeters: { samplePoint in
                let distance = samplePointDistance(samplePoint)
                switch distance {
                case 0...0.5:
                    return 100
                case 9.5...10.5:
                    return 120
                case 19.5...20.5:
                    return 110
                default:
                    return 140
                }
            },
            samplingConfig: DrawingLineElevationSamplingConfig(
                minimumSpacingMeters: 10,
                targetSampleCount: 1_000
            )
        )

        #expect(result.failureReason == nil)
        #expect(abs(result.stats.totalAscentMeters - 50) < toleranceMeters)
        #expect(abs(result.stats.totalDescentMeters - 10) < toleranceMeters)
    }

    @Test func poiBasicStatsShowPlaceholderElevationWhenUnavailable() {
        let drawing = MapDrawing(id: "1", featureType: .poi, points: [origin])

        let stats = buildDrawingBasicStats(drawing)

        #expect(stats.first(where: { $0.label == "Elevation" })?.value == "--")
    }

    @Test func poiBasicStatsShowStoredElevationWhenAvailable() {
        let drawing = MapDrawing(id: "1", featureType: .poi, points: [origin]).withPoiElevationMeters(123.4)

        let stats = buildDrawingBasicStats(drawing)

        #expect(stats.first(where: { $0.label == "Elevation" })?.value == "123 m")
    }

    @Test func poiCoordinatesStatUsesCopyableFiveDecimalFormatting() {
        let drawing = MapDrawing(
            id: "1",
            featureType: .poi,
            points: [GeoPoint(latitude: -36.123456, longitude: 148.654321)]
        )

        let stat = try! #require(drawing.poiCoordinatesStat())

        #expect(stat.value == "-36.12346, 148.65432")
        #expect(stat.copyText == stat.value)
    }

    @Test func resolveSelectedPoiDistanceDisplayUsesFreshCurrentLocation() {
        let now = 5_000.0
        let currentLocation = testLocationFix(
            latitude: 0,
            longitude: 0,
            capturedAtUptimeSeconds: now - 1
        )

        let display = resolveSelectedPoiDistanceDisplay(
            poiPoint: GeoPoint(latitude: 0, longitude: 0.001),
            currentUserLocation: currentLocation,
            fallbackLastKnownLocation: testLocationFix(
                latitude: 10,
                longitude: 10,
                capturedAtUptimeSeconds: now - 1
            ),
            nowUptimeSeconds: now
        )

        #expect(display == "111 m")
    }

    @Test func resolveSelectedPoiDistanceDisplayAsyncSkipsFallbackWhenCurrentLocationIsFresh() async {
        let now = 5_000.0
        let fallbackRequestCounter = FallbackRequestCounter()

        let display = await resolveSelectedPoiDistanceDisplay(
            poiPoint: GeoPoint(latitude: 0, longitude: 0.001),
            currentUserLocation: testLocationFix(
                latitude: 0,
                longitude: 0,
                capturedAtUptimeSeconds: now - 1
            ),
            nowUptimeSeconds: now,
            loadFallbackLastKnownLocation: {
                await fallbackRequestCounter.increment()
                return PoiDistanceLocationFix(
                    latitude: 10,
                    longitude: 10,
                    provider: "gps",
                    hasAccuracy: true,
                    accuracyMeters: 8,
                    capturedAtUptimeSeconds: now - 1
                )
            }
        )

        #expect(display == "111 m")
        #expect(await fallbackRequestCounter.value == 0)
    }

    @Test func resolveSelectedPoiDistanceDisplayFallsBackToFreshLastKnownLocation() {
        let now = 5_000.0
        let currentLocation = testLocationFix(
            latitude: 0,
            longitude: 0,
            capturedAtUptimeSeconds: now - 20
        )

        let display = resolveSelectedPoiDistanceDisplay(
            poiPoint: GeoPoint(latitude: 0, longitude: 0.001),
            currentUserLocation: currentLocation,
            fallbackLastKnownLocation: testLocationFix(
                latitude: 0,
                longitude: 0,
                capturedAtUptimeSeconds: now - 1
            ),
            nowUptimeSeconds: now
        )

        #expect(display == "111 m")
    }

    @Test func resolveSelectedPoiDistanceDisplayReturnsPlaceholderWhenLocationsUnavailableOrStale() {
        let now = 5_000.0
        let currentLocation = testLocationFix(
            latitude: 0,
            longitude: 0,
            capturedAtUptimeSeconds: now - 20
        )

        let display = resolveSelectedPoiDistanceDisplay(
            poiPoint: GeoPoint(latitude: 0, longitude: 0.001),
            currentUserLocation: currentLocation,
            fallbackLastKnownLocation: testLocationFix(
                latitude: 0,
                longitude: 0,
                capturedAtUptimeSeconds: now - 20
            ),
            nowUptimeSeconds: now
        )

        #expect(display == "--")
    }

    @Test func resolveSelectedPoiDistanceDisplayAsyncLoadsFallbackWhenCurrentLocationIsStale() async {
        let now = 5_000.0
        let fallbackRequestCounter = FallbackRequestCounter()

        let display = await resolveSelectedPoiDistanceDisplay(
            poiPoint: GeoPoint(latitude: 0, longitude: 0.001),
            currentUserLocation: testLocationFix(
                latitude: 0,
                longitude: 0,
                capturedAtUptimeSeconds: now - 20
            ),
            nowUptimeSeconds: now,
            loadFallbackLastKnownLocation: {
                await fallbackRequestCounter.increment()
                return PoiDistanceLocationFix(
                    latitude: 0,
                    longitude: 0,
                    provider: "gps",
                    hasAccuracy: true,
                    accuracyMeters: 8,
                    capturedAtUptimeSeconds: now - 1
                )
            }
        )

        #expect(display == "111 m")
        #expect(await fallbackRequestCounter.value == 1)
    }

    @Test func resolveSelectedPoiDistanceDisplayRejectsFallbackWithoutProviderMetadata() {
        let now = 5_000.0

        let display = resolveSelectedPoiDistanceDisplay(
            poiPoint: GeoPoint(latitude: 0, longitude: 0.001),
            currentUserLocation: testLocationFix(
                latitude: 0,
                longitude: 0,
                capturedAtUptimeSeconds: now - 20
            ),
            fallbackLastKnownLocation: PoiDistanceLocationFix(
                latitude: 0,
                longitude: 0,
                provider: nil,
                hasAccuracy: true,
                accuracyMeters: 8,
                capturedAtUptimeSeconds: now - 1
            ),
            nowUptimeSeconds: now
        )

        #expect(display == "--")
    }

    @Test func selectedPoiPointOrNullReturnsPointOnlyForPoiDrawings() {
        let poiPoint = GeoPoint(latitude: -36, longitude: 148)
        let poiDrawing = MapDrawing(id: "1", featureType: .poi, points: [poiPoint])
        let lineDrawing = MapDrawing(
            id: "2",
            featureType: .line,
            points: [poiPoint, GeoPoint(latitude: -36.1, longitude: 148.1)]
        )

        #expect(poiDrawing.selectedPoiPointOrNull() == poiPoint)
        #expect(lineDrawing.selectedPoiPointOrNull() == nil)
    }

    @Test func resolveSelectedPoiElevationUpdateSanitizesNonFiniteValues() {
        let drawing = MapDrawing(id: "1", featureType: .poi, points: [origin])

        let invalid = resolveSelectedPoiElevationUpdate(selectedDrawing: drawing) { _ in .infinity }
        let valid = resolveSelectedPoiElevationUpdate(selectedDrawing: drawing) { _ in 321.9 }

        #expect(invalid == SelectedPoiElevationUpdate(drawingID: "1", elevationMeters: nil))
        #expect(valid == SelectedPoiElevationUpdate(drawingID: "1", elevationMeters: 321.9))
    }

    private func samplePointDistance(_ point: GeoPoint) -> Double {
        segmentDistanceMeters(origin, point)
    }

    private func lineDrawing(_ points: GeoPoint...) -> MapDrawing {
        MapDrawing(id: "1", featureType: .line, points: points)
    }

    private func offsetPoint(
        _ base: GeoPoint,
        eastMeters: Double = 0,
        northMeters: Double = 0
    ) -> GeoPoint {
        GeoPoint(
            latitude: base.latitude + (northMeters / 111_320),
            longitude: base.longitude + (eastMeters / (111_320 * cos(base.latitude * .pi / 180)))
        )
    }

    private func testLocationFix(
        latitude: Double,
        longitude: Double,
        capturedAtUptimeSeconds: TimeInterval,
        accuracyMeters: Double = 8
    ) -> PoiDistanceLocationFix {
        PoiDistanceLocationFix(
            latitude: latitude,
            longitude: longitude,
            provider: "gps",
            hasAccuracy: true,
            accuracyMeters: accuracyMeters,
            capturedAtUptimeSeconds: capturedAtUptimeSeconds
        )
    }
}

private actor FallbackRequestCounter {
    private(set) var value = 0

    func increment() {
        value += 1
    }
}
