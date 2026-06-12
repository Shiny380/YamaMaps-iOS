import Foundation

enum OfflineTileCountEstimator {
    static func estimate(
        bounds: RegionBounds,
        minZoom: Int,
        maxZoom: Int,
        enabledSourceCount: Int,
        maxTileCount: Int
    ) -> OfflineTileCountEstimate {
        let tileCount = calculateTileCount(
            bounds: bounds,
            minZoom: minZoom,
            maxZoom: maxZoom,
            enabledSourceCount: enabledSourceCount
        )
        return OfflineTileCountEstimate(
            tileCount: tileCount,
            isOverLimit: isOverLimit(tileCount: tileCount, maxTileCount: maxTileCount)
        )
    }

    static func calculateTileCount(
        bounds: RegionBounds,
        minZoom: Int,
        maxZoom: Int,
        enabledSourceCount: Int
    ) -> Int {
        guard maxZoom >= minZoom else {
            return 0
        }

        var totalTiles = 0
        for zoom in minZoom...maxZoom {
            let scale = 1 << zoom
            let northWest = latLonToTile(lat: bounds.north, lon: bounds.west, scale: scale)
            let southEast = latLonToTile(lat: bounds.south, lon: bounds.east, scale: scale)
            let tileXCount = southEast.x - northWest.x + 1
            let tileYCount = southEast.y - northWest.y + 1
            totalTiles += tileXCount * tileYCount
        }

        let sourceMultiplier = max(0, enabledSourceCount) + 1
        return totalTiles * sourceMultiplier
    }

    static func isOverLimit(tileCount: Int, maxTileCount: Int) -> Bool {
        tileCount > maxTileCount
    }

    private static func latLonToTile(lat: Double, lon: Double, scale: Int) -> (x: Int, y: Int) {
        let x = Int(((lon + 180) / 360) * Double(scale))
        let latitudeRadians = lat * .pi / 180
        let y = Int(((1 - Foundation.asinh(Foundation.tan(latitudeRadians)) / .pi) / 2) * Double(scale))
        return (x, y)
    }
}

struct OfflineTileCountEstimate: Equatable, Sendable {
    let tileCount: Int
    let isOverLimit: Bool
}
