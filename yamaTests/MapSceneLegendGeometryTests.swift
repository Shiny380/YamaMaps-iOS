import Testing
@testable import yama

struct MapSceneLegendGeometryTests {
    @Test func buildColorWheelSegmentsReturnsClockwiseEqualSegments() {
        let segments = buildColorWheelSegments(items: [
            LegendItem(label: "N", color: "#00FF00"),
            LegendItem(label: "E", color: "#FFFF00"),
            LegendItem(label: "S", color: "#FFA500"),
            LegendItem(label: "W", color: "#FF0000")
        ])

        #expect(segments.count == 4)
        #expect(segments[0].item.label == "N")
        #expect(segments[0].startAngle == -135)
        #expect(segments[0].sweepAngle == 90)
        #expect(segments[0].midAngle == -90)
        #expect(segments[1].item.label == "E")
        #expect(segments[1].startAngle == -45)
        #expect(segments[2].item.label == "S")
        #expect(segments[2].startAngle == 45)
        #expect(segments[3].item.label == "W")
        #expect(segments[3].startAngle == 135)
    }

    @Test func buildColorWheelSegmentsReturnsEmptyForNoItems() {
        #expect(buildColorWheelSegments(items: []).isEmpty)
    }
}
