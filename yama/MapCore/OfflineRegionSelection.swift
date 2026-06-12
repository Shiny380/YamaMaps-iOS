import Foundation

enum OfflineSelectionRectangleCorner: CaseIterable, Sendable {
    case northWest
    case northEast
    case southEast
    case southWest
}

struct OfflineSelectionVertex: Equatable, Sendable, Codable {
    let latitude: Double
    let longitude: Double
}

struct OfflineSelectionRectangle: Equatable, Sendable, Codable {
    let north: Double
    let east: Double
    let south: Double
    let west: Double
    let rotationDegrees: Double

    init(north: Double, east: Double, south: Double, west: Double, rotationDegrees: Double = 0) {
        self.north = max(north, south)
        self.east = max(east, west)
        self.south = min(north, south)
        self.west = min(east, west)
        self.rotationDegrees = rotationDegrees
    }

    static func fromCorners(
        firstCorner: OfflineSelectionVertex,
        secondCorner: OfflineSelectionVertex
    ) -> OfflineSelectionRectangle {
        OfflineSelectionRectangle(
            north: max(firstCorner.latitude, secondCorner.latitude),
            east: max(firstCorner.longitude, secondCorner.longitude),
            south: min(firstCorner.latitude, secondCorner.latitude),
            west: min(firstCorner.longitude, secondCorner.longitude)
        )
    }

    init?(vertices: [OfflineSelectionVertex]) {
        guard vertices.count >= 2 else {
            return nil
        }

        self.init(
            north: vertices.map(\.latitude).max() ?? 0,
            east: vertices.map(\.longitude).max() ?? 0,
            south: vertices.map(\.latitude).min() ?? 0,
            west: vertices.map(\.longitude).min() ?? 0
        )
    }

    var bounds: RegionBounds {
        RegionBounds(north: north, east: east, south: south, west: west)
    }

    var vertices: [OfflineSelectionVertex] {
        [
            OfflineSelectionVertex(latitude: south, longitude: west),
            OfflineSelectionVertex(latitude: south, longitude: east),
            OfflineSelectionVertex(latitude: north, longitude: east),
            OfflineSelectionVertex(latitude: north, longitude: west)
        ]
    }

    func point(for corner: OfflineSelectionRectangleCorner) -> OfflineSelectionVertex {
        switch corner {
        case .northWest:
            OfflineSelectionVertex(latitude: north, longitude: west)
        case .northEast:
            OfflineSelectionVertex(latitude: north, longitude: east)
        case .southEast:
            OfflineSelectionVertex(latitude: south, longitude: east)
        case .southWest:
            OfflineSelectionVertex(latitude: south, longitude: west)
        }
    }

    func moving(
        corner: OfflineSelectionRectangleCorner,
        to newCorner: OfflineSelectionVertex
    ) -> OfflineSelectionRectangle {
        switch corner {
        case .northWest:
            OfflineSelectionRectangle(north: newCorner.latitude, east: east, south: south, west: newCorner.longitude)
        case .northEast:
            OfflineSelectionRectangle(north: newCorner.latitude, east: newCorner.longitude, south: south, west: west)
        case .southEast:
            OfflineSelectionRectangle(north: north, east: newCorner.longitude, south: newCorner.latitude, west: west)
        case .southWest:
            OfflineSelectionRectangle(north: north, east: east, south: newCorner.latitude, west: newCorner.longitude)
        }
    }
}

struct OfflineRegionSelectionDraft: Equatable, Sendable, Codable {
    var vertices: [OfflineSelectionVertex]
    var userLabel: String
    var pendingAccept: Bool
    var minZoom: Double
    var maxZoom: Double

    init(
        vertices: [OfflineSelectionVertex] = [],
        userLabel: String = "",
        pendingAccept: Bool = false,
        minZoom: Double = 0,
        maxZoom: Double = 0
    ) {
        self.vertices = vertices
        self.userLabel = userLabel
        self.pendingAccept = pendingAccept
        self.minZoom = minZoom
        self.maxZoom = maxZoom
    }

    var isEmpty: Bool {
        rectangleVertices.isEmpty
    }

    var rectangle: OfflineSelectionRectangle? {
        OfflineSelectionRectangle(vertices: vertices)
    }

    var rectangleVertices: [OfflineSelectionVertex] {
        rectangle?.vertices ?? []
    }

    mutating func clear() {
        vertices = []
        userLabel = ""
        pendingAccept = false
    }

    mutating func setRectangleFromCorners(
        firstCorner: OfflineSelectionVertex,
        secondCorner: OfflineSelectionVertex
    ) {
        vertices = OfflineSelectionRectangle
            .fromCorners(firstCorner: firstCorner, secondCorner: secondCorner)
            .vertices
    }

    mutating func normalizeToRectangle() {
        vertices = rectangleVertices
    }

    mutating func updateRectangleCorner(
        corner: OfflineSelectionRectangleCorner,
        newCorner: OfflineSelectionVertex
    ) {
        guard let rectangle else {
            return
        }
        vertices = rectangle.moving(corner: corner, to: newCorner).vertices
    }

    mutating func setVerticesAsRectangle(_ vertices: [OfflineSelectionVertex]) {
        self.vertices = OfflineSelectionRectangle(vertices: vertices)?.vertices ?? []
    }

    func snapshot() -> OfflineRegionSelection {
        OfflineRegionSelection(
            vertices: rectangleVertices,
            userLabel: userLabel,
            minZoom: minZoom,
            maxZoom: maxZoom
        )
    }
}

struct OfflineRegionSelection: Equatable, Sendable, Codable {
    let vertices: [OfflineSelectionVertex]
    let userLabel: String
    let minZoom: Double
    let maxZoom: Double

    var bounds: RegionBounds? {
        OfflineSelectionRectangle(vertices: vertices)?.bounds
    }
}
