import Testing
@testable import yama

struct RollingMedianElevationFilterTests {
    @Test func medianOfThreeRejectsIsolatedSpike() {
        var filter = RollingMedianElevationFilter()

        #expect(filter.filter(100) == 100)
        #expect(filter.filter(100.2) == 100.1)
        #expect(filter.filter(110) == 100.2)
        #expect(filter.filter(100.1) == 100.2)
    }

    @Test func resetDropsPriorStreamSamples() {
        var filter = RollingMedianElevationFilter()
        _ = filter.filter(100)
        _ = filter.filter(101)
        _ = filter.filter(102)

        filter.reset()

        #expect(filter.filter(10) == 10)
    }
}
