import Testing
@testable import yama

struct MapCompassHeadingResolverTests {
    @Test func prefersTrueHeadingWhenValid() {
        let heading = MapCompassHeadingResolver.preferredHeadingDegrees(
            trueHeading: 725,
            magneticHeading: 120,
            accuracy: 5
        )

        #expect(heading == 5)
    }

    @Test func fallsBackToMagneticHeadingWhenTrueHeadingUnavailable() {
        let heading = MapCompassHeadingResolver.preferredHeadingDegrees(
            trueHeading: -1,
            magneticHeading: 270,
            accuracy: 5
        )

        #expect(heading == 270)
    }

    @Test func returnsNilWhenHeadingAccuracyInvalid() {
        let heading = MapCompassHeadingResolver.preferredHeadingDegrees(
            trueHeading: 20,
            magneticHeading: 40,
            accuracy: -1
        )

        #expect(heading == nil)
    }

    @Test func returnsNilWhenNoFiniteHeadingAvailable() {
        let heading = MapCompassHeadingResolver.preferredHeadingDegrees(
            trueHeading: .nan,
            magneticHeading: -.infinity,
            accuracy: 5
        )

        #expect(heading == nil)
    }
}
