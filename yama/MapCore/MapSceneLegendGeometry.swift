import Foundation

struct ColorWheelSegment: Equatable {
    let item: LegendItem
    let startAngle: Double
    let sweepAngle: Double

    var midAngle: Double {
        startAngle + (sweepAngle / 2)
    }
}

func buildColorWheelSegments(items: [LegendItem]) -> [ColorWheelSegment] {
    guard !items.isEmpty else {
        return []
    }

    let sweepAngle = 360.0 / Double(items.count)
    let startOffset = -90.0 - (sweepAngle / 2)

    return items.enumerated().map { index, item in
        ColorWheelSegment(
            item: item,
            startAngle: startOffset + (Double(index) * sweepAngle),
            sweepAngle: sweepAngle
        )
    }
}
