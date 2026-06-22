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
}
