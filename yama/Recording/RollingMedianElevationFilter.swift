import Foundation

struct RollingMedianElevationFilter: Equatable, Sendable {
    private let windowSize: Int
    private var samples: [Double] = []

    init(windowSize: Int = 3) {
        precondition(windowSize > 0, "windowSize must be positive")
        self.windowSize = windowSize
    }

    mutating func filter(_ elevationMeters: Double) -> Double {
        precondition(elevationMeters.isFinite, "elevationMeters must be finite")

        samples.append(elevationMeters)
        if samples.count > windowSize {
            samples.removeFirst()
        }

        let sortedSamples = samples.sorted()
        let upperMiddleIndex = sortedSamples.count / 2
        if sortedSamples.count.isMultiple(of: 2) {
            return (sortedSamples[upperMiddleIndex - 1] + sortedSamples[upperMiddleIndex]) / 2
        }
        return sortedSamples[upperMiddleIndex]
    }

    mutating func reset() {
        samples.removeAll(keepingCapacity: true)
    }
}
