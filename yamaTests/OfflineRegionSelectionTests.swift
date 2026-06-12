import Foundation
import Testing
@testable import yama

struct OfflineRegionSelectionTests {
    private let tolerance = 1e-9

    @Test func setRectangleFromCornersCreatesAxisAlignedRectangle() {
        var selection = OfflineRegionSelectionDraft()

        selection.setRectangleFromCorners(
            firstCorner: OfflineSelectionVertex(latitude: -36.0, longitude: 148.0),
            secondCorner: OfflineSelectionVertex(latitude: -35.5, longitude: 148.5)
        )

        let rectangle = selection.rectangle
        let bounds = rectangle?.bounds

        #expect(abs((rectangle?.rotationDegrees ?? 0) - 0) < tolerance)
        #expect(abs((bounds?.north ?? 0) - -35.5) < tolerance)
        #expect(abs((bounds?.east ?? 0) - 148.5) < tolerance)
        #expect(abs((bounds?.south ?? 0) - -36.0) < tolerance)
        #expect(abs((bounds?.west ?? 0) - 148.0) < tolerance)
    }

    @Test func updateRectangleCornerPreservesRectangleAndAxisAlignment() {
        var selection = OfflineRegionSelectionDraft()
        selection.setRectangleFromCorners(
            firstCorner: OfflineSelectionVertex(latitude: -36.0, longitude: 148.0),
            secondCorner: OfflineSelectionVertex(latitude: -35.5, longitude: 148.5)
        )

        selection.updateRectangleCorner(
            corner: .northEast,
            newCorner: OfflineSelectionVertex(latitude: -35.25, longitude: 148.75)
        )

        let rectangle = selection.rectangle
        let bounds = rectangle?.bounds

        #expect(abs((rectangle?.rotationDegrees ?? 0) - 0) < tolerance)
        #expect(abs((bounds?.north ?? 0) - -35.25) < tolerance)
        #expect(abs((bounds?.east ?? 0) - 148.75) < tolerance)
        #expect(abs((bounds?.south ?? 0) - -36.0) < tolerance)
        #expect(abs((bounds?.west ?? 0) - 148.0) < tolerance)
    }

    @Test func setVerticesAsRectangleNormalizesSkewedVerticesToBoundingRectangle() {
        var selection = OfflineRegionSelectionDraft()

        selection.setVerticesAsRectangle([
            OfflineSelectionVertex(latitude: -36.0, longitude: 148.1),
            OfflineSelectionVertex(latitude: -35.9, longitude: 148.7),
            OfflineSelectionVertex(latitude: -35.4, longitude: 148.5),
            OfflineSelectionVertex(latitude: -35.6, longitude: 148.0)
        ])

        let vertices = selection.rectangleVertices
        let bounds = selection.rectangle?.bounds

        #expect(vertices.count == 4)
        #expect(abs((bounds?.north ?? 0) - -35.4) < tolerance)
        #expect(abs((bounds?.east ?? 0) - 148.7) < tolerance)
        #expect(abs((bounds?.south ?? 0) - -36.0) < tolerance)
        #expect(abs((bounds?.west ?? 0) - 148.0) < tolerance)
        #expect(vertices.contains(OfflineSelectionVertex(latitude: -36.0, longitude: 148.0)))
        #expect(vertices.contains(OfflineSelectionVertex(latitude: -36.0, longitude: 148.7)))
        #expect(vertices.contains(OfflineSelectionVertex(latitude: -35.4, longitude: 148.7)))
        #expect(vertices.contains(OfflineSelectionVertex(latitude: -35.4, longitude: 148.0)))
    }
}
