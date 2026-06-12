import Foundation
import Testing
@testable import yama

struct OfflineTileCountEstimatorTests {
    @Test func calculateTileCountCountsEnabledSourcesPlusBaseSource() {
        let bounds = RegionBounds(north: 10, east: 10, south: -10, west: -10)

        let tileCount = OfflineTileCountEstimator.calculateTileCount(
            bounds: bounds,
            minZoom: 0,
            maxZoom: 0,
            enabledSourceCount: 2
        )

        #expect(tileCount == 3)
    }

    @Test func overLimitReturnsTrueOnlyAboveLimit() {
        #expect(!OfflineTileCountEstimator.isOverLimit(tileCount: 5000, maxTileCount: 5000))
        #expect(OfflineTileCountEstimator.isOverLimit(tileCount: 5001, maxTileCount: 5000))
    }
}
