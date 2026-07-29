import Testing
@testable import yama

struct DrawingElevationChartTests {
    @Test func chartDomainAddsPaddingForFlatProfiles() {
        let domain = drawingElevationChartDomain(
            for: [
                ElevationProfileSample(distanceMeters: 0, elevationMeters: 123),
                ElevationProfileSample(distanceMeters: 10, elevationMeters: 123)
            ]
        )

        #expect(domain.lowerBound == 122)
        #expect(domain.upperBound == 124)
    }

    @Test func chartDomainUsesExactExtremesForVaryingProfiles() {
        let domain = drawingElevationChartDomain(
            for: [
                ElevationProfileSample(distanceMeters: 0, elevationMeters: 98.2),
                ElevationProfileSample(distanceMeters: 10, elevationMeters: 123.4),
                ElevationProfileSample(distanceMeters: 20, elevationMeters: 105.6)
            ]
        )

        #expect(domain.lowerBound == 98.2)
        #expect(domain.upperBound == 123.4)
    }

    @Test func axisFormatterMatchesAndroidRoundingRules() {
        #expect(formatDrawingElevationAxisValue(123.0) == "123")
        #expect(formatDrawingElevationAxisValue(123.04) == "123")
        #expect(formatDrawingElevationAxisValue(123.05) == "123.1")
        #expect(formatDrawingElevationAxisValue(123.44) == "123.4")
    }

    @Test func nearestSampleReturnsClosestMatch() {
        let samples = [
            ElevationProfileSample(distanceMeters: 0, elevationMeters: 100),
            ElevationProfileSample(distanceMeters: 50, elevationMeters: 120),
            ElevationProfileSample(distanceMeters: 100, elevationMeters: 140)
        ]

        #expect(nearestElevationProfileSample(toDistanceMeters: 52, in: samples) == samples[1])
        #expect(nearestElevationProfileSample(toDistanceMeters: 88, in: samples) == samples[2])
    }

    @Test func nearestSampleReturnsExactMatches() {
        let samples = [
            ElevationProfileSample(distanceMeters: 0, elevationMeters: 100),
            ElevationProfileSample(distanceMeters: 50, elevationMeters: 120),
            ElevationProfileSample(distanceMeters: 100, elevationMeters: 140),
            ElevationProfileSample(distanceMeters: 150, elevationMeters: 160)
        ]

        #expect(nearestElevationProfileSample(toDistanceMeters: 0, in: samples) == samples[0])
        #expect(nearestElevationProfileSample(toDistanceMeters: 50, in: samples) == samples[1])
        #expect(nearestElevationProfileSample(toDistanceMeters: 150, in: samples) == samples[3])
    }

    @Test func nearestSampleChoosesNearestNeighborBetweenSamples() {
        let samples = [
            ElevationProfileSample(distanceMeters: 0, elevationMeters: 100),
            ElevationProfileSample(distanceMeters: 50, elevationMeters: 120),
            ElevationProfileSample(distanceMeters: 100, elevationMeters: 140)
        ]

        #expect(nearestElevationProfileSample(toDistanceMeters: 24, in: samples) == samples[0])
        #expect(nearestElevationProfileSample(toDistanceMeters: 26, in: samples) == samples[1])
        #expect(nearestElevationProfileSample(toDistanceMeters: 74, in: samples) == samples[1])
        #expect(nearestElevationProfileSample(toDistanceMeters: 76, in: samples) == samples[2])
    }

    @Test func nearestSampleClampsToChartEdges() {
        let samples = [
            ElevationProfileSample(distanceMeters: 10, elevationMeters: 100),
            ElevationProfileSample(distanceMeters: 20, elevationMeters: 120),
            ElevationProfileSample(distanceMeters: 30, elevationMeters: 140)
        ]

        #expect(nearestElevationProfileSample(toDistanceMeters: -5, in: samples) == samples[0])
        #expect(nearestElevationProfileSample(toDistanceMeters: 999, in: samples) == samples[2])
    }

    @Test func nearestSampleIndexMatchesResolvedSample() {
        let samples = [
            ElevationProfileSample(distanceMeters: 0, elevationMeters: 100),
            ElevationProfileSample(distanceMeters: 50, elevationMeters: 120),
            ElevationProfileSample(distanceMeters: 100, elevationMeters: 140)
        ]

        #expect(nearestElevationProfileSampleIndex(toDistanceMeters: -5, in: samples) == 0)
        #expect(nearestElevationProfileSampleIndex(toDistanceMeters: 50, in: samples) == 1)
        #expect(nearestElevationProfileSampleIndex(toDistanceMeters: 76, in: samples) == 2)
        #expect(nearestElevationProfileSampleIndex(toDistanceMeters: 999, in: samples) == 2)
    }

    @Test func nearestSampleReturnsNilForEmptyInput() {
        #expect(nearestElevationProfileSample(toDistanceMeters: 10, in: []) == nil)
        #expect(nearestElevationProfileSampleIndex(toDistanceMeters: 10, in: []) == nil)
    }
}
