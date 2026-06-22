import Foundation

enum RectangleCornerHandle: String, CaseIterable, Equatable, Sendable, Codable {
    case southWest
    case southEast
    case northEast
    case northWest

    var opposite: RectangleCornerHandle {
        switch self {
        case .southWest:
            .northEast
        case .southEast:
            .northWest
        case .northEast:
            .southWest
        case .northWest:
            .southEast
        }
    }
}

enum EllipseAxis: String, CaseIterable, Equatable, Sendable, Codable {
    case north
    case south
    case east
    case west
}

struct RectangleGeometry: Equatable, Sendable, Codable {
    let center: GeoPoint
    let halfWidthMeters: Double
    let halfHeightMeters: Double
    let rotationDegrees: Double

    var perimeterMeters: Double {
        4.0 * (halfWidthMeters + halfHeightMeters)
    }

    func renderPoints() -> [GeoPoint] {
        [
            point(for: .southWest),
            point(for: .southEast),
            point(for: .northEast),
            point(for: .northWest)
        ]
    }

    func translatedBy(deltaLatitude: Double, deltaLongitude: Double) -> RectangleGeometry {
        RectangleGeometry(
            center: center.translatedBy(deltaLatitude: deltaLatitude, deltaLongitude: deltaLongitude),
            halfWidthMeters: halfWidthMeters,
            halfHeightMeters: halfHeightMeters,
            rotationDegrees: rotationDegrees
        )
    }

    func topAnchorPoint() -> GeoPoint {
        localPointToGeoPoint(
            center: center,
            localPoint: rotateLocalPoint(
                ShapeLocalPoint(xMeters: 0, yMeters: halfHeightMeters),
                rotationDegrees: rotationDegrees
            )
        )
    }

    func rotateHandlePoint() -> GeoPoint {
        localPointToGeoPoint(
            center: center,
            localPoint: rotateLocalPoint(
                ShapeLocalPoint(xMeters: 0, yMeters: halfHeightMeters + rotateHandleOffsetMeters()),
                rotationDegrees: rotationDegrees
            )
        )
    }

    func point(for corner: RectangleCornerHandle) -> GeoPoint {
        let localPoint: ShapeLocalPoint
        switch corner {
        case .southWest:
            localPoint = ShapeLocalPoint(xMeters: -halfWidthMeters, yMeters: -halfHeightMeters)
        case .southEast:
            localPoint = ShapeLocalPoint(xMeters: halfWidthMeters, yMeters: -halfHeightMeters)
        case .northEast:
            localPoint = ShapeLocalPoint(xMeters: halfWidthMeters, yMeters: halfHeightMeters)
        case .northWest:
            localPoint = ShapeLocalPoint(xMeters: -halfWidthMeters, yMeters: halfHeightMeters)
        }

        return localPointToGeoPoint(
            center: center,
            localPoint: rotateLocalPoint(localPoint, rotationDegrees: rotationDegrees)
        )
    }

    func moveCorner(_ corner: RectangleCornerHandle, to newPoint: GeoPoint) -> RectangleGeometry {
        RectangleGeometry.fromCorners(
            firstCorner: point(for: corner.opposite),
            secondCorner: newPoint,
            rotationDegrees: rotationDegrees
        )
    }

    func rotateTo(handlePoint: GeoPoint) -> RectangleGeometry {
        guard let updatedRotation = rotationDegreesForTopHandle(center: center, handlePoint: handlePoint) else {
            return self
        }

        if updatedRotation == rotationDegrees {
            return self
        }

        return RectangleGeometry(
            center: center,
            halfWidthMeters: halfWidthMeters,
            halfHeightMeters: halfHeightMeters,
            rotationDegrees: updatedRotation
        )
    }

    private func rotateHandleOffsetMeters() -> Double {
        max(max(halfWidthMeters, halfHeightMeters) * rotateHandleOffsetScale, minimumRotateHandleOffsetMeters)
    }

    static func fromCorners(
        firstCorner: GeoPoint,
        secondCorner: GeoPoint,
        rotationDegrees: Double = 0
    ) -> RectangleGeometry {
        let center = midpoint(firstCorner, secondCorner)
        let normalizedRotation = normalizeRotationDegrees(rotationDegrees)
        let firstLocal = rotateLocalPoint(
            geoPointToLocalPoint(point: firstCorner, center: center),
            rotationDegrees: -normalizedRotation
        )
        let secondLocal = rotateLocalPoint(
            geoPointToLocalPoint(point: secondCorner, center: center),
            rotationDegrees: -normalizedRotation
        )

        return RectangleGeometry(
            center: center,
            halfWidthMeters: max(abs(firstLocal.xMeters), abs(secondLocal.xMeters)),
            halfHeightMeters: max(abs(firstLocal.yMeters), abs(secondLocal.yMeters)),
            rotationDegrees: normalizedRotation
        )
    }

    static func fromRenderPoints(_ points: [GeoPoint]) -> RectangleGeometry {
        guard !points.isEmpty else {
            return RectangleGeometry(center: GeoPoint(latitude: 0, longitude: 0), halfWidthMeters: 0, halfHeightMeters: 0, rotationDegrees: 0)
        }

        return fromCorners(
            firstCorner: GeoPoint(
                latitude: points.map(\.latitude).min() ?? 0,
                longitude: points.map(\.longitude).min() ?? 0
            ),
            secondCorner: GeoPoint(
                latitude: points.map(\.latitude).max() ?? 0,
                longitude: points.map(\.longitude).max() ?? 0
            )
        )
    }
}

struct EllipseGeometry: Equatable, Sendable, Codable {
    let center: GeoPoint
    let radiusXMeters: Double
    let radiusYMeters: Double
    let rotationDegrees: Double

    func renderPoints() -> [GeoPoint] {
        guard radiusXMeters > 0, radiusYMeters > 0 else {
            return []
        }

        return (0..<ellipseSegments).map { index in
            let theta = (2.0 * Double.pi * Double(index)) / Double(ellipseSegments)
            return localPointToGeoPoint(
                center: center,
                localPoint: rotateLocalPoint(
                    ShapeLocalPoint(
                        xMeters: radiusXMeters * cos(theta),
                        yMeters: radiusYMeters * sin(theta)
                    ),
                    rotationDegrees: rotationDegrees
                )
            )
        }
    }

    func translatedBy(deltaLatitude: Double, deltaLongitude: Double) -> EllipseGeometry {
        EllipseGeometry(
            center: center.translatedBy(deltaLatitude: deltaLatitude, deltaLongitude: deltaLongitude),
            radiusXMeters: radiusXMeters,
            radiusYMeters: radiusYMeters,
            rotationDegrees: rotationDegrees
        )
    }

    func topAnchorPoint() -> GeoPoint {
        point(for: .north)
    }

    func rotateHandlePoint() -> GeoPoint {
        localPointToGeoPoint(
            center: center,
            localPoint: rotateLocalPoint(
                ShapeLocalPoint(xMeters: 0, yMeters: radiusYMeters + rotateHandleOffsetMeters()),
                rotationDegrees: rotationDegrees
            )
        )
    }

    func point(for axis: EllipseAxis) -> GeoPoint {
        let localPoint: ShapeLocalPoint
        switch axis {
        case .north:
            localPoint = ShapeLocalPoint(xMeters: 0, yMeters: radiusYMeters)
        case .south:
            localPoint = ShapeLocalPoint(xMeters: 0, yMeters: -radiusYMeters)
        case .east:
            localPoint = ShapeLocalPoint(xMeters: radiusXMeters, yMeters: 0)
        case .west:
            localPoint = ShapeLocalPoint(xMeters: -radiusXMeters, yMeters: 0)
        }

        return localPointToGeoPoint(
            center: center,
            localPoint: rotateLocalPoint(localPoint, rotationDegrees: rotationDegrees)
        )
    }

    func moveAxisHandle(_ axis: EllipseAxis, to newPoint: GeoPoint) -> EllipseGeometry {
        let localPoint = rotateLocalPoint(
            geoPointToLocalPoint(point: newPoint, center: center),
            rotationDegrees: -rotationDegrees
        )

        switch axis {
        case .north, .south:
            return EllipseGeometry(
                center: center,
                radiusXMeters: radiusXMeters,
                radiusYMeters: max(abs(localPoint.yMeters), minimumEllipseRadiusMeters),
                rotationDegrees: rotationDegrees
            )
        case .east, .west:
            return EllipseGeometry(
                center: center,
                radiusXMeters: max(abs(localPoint.xMeters), minimumEllipseRadiusMeters),
                radiusYMeters: radiusYMeters,
                rotationDegrees: rotationDegrees
            )
        }
    }

    func rotateTo(handlePoint: GeoPoint) -> EllipseGeometry {
        guard let updatedRotation = rotationDegreesForTopHandle(center: center, handlePoint: handlePoint) else {
            return self
        }

        if updatedRotation == rotationDegrees {
            return self
        }

        return EllipseGeometry(
            center: center,
            radiusXMeters: radiusXMeters,
            radiusYMeters: radiusYMeters,
            rotationDegrees: updatedRotation
        )
    }

    private func rotateHandleOffsetMeters() -> Double {
        max(max(radiusXMeters, radiusYMeters) * rotateHandleOffsetScale, minimumRotateHandleOffsetMeters)
    }

    static func fromCorners(
        firstCorner: GeoPoint,
        secondCorner: GeoPoint,
        rotationDegrees: Double = 0
    ) -> EllipseGeometry {
        let center = midpoint(firstCorner, secondCorner)
        let normalizedRotation = normalizeRotationDegrees(rotationDegrees)
        let firstLocal = rotateLocalPoint(
            geoPointToLocalPoint(point: firstCorner, center: center),
            rotationDegrees: -normalizedRotation
        )
        let secondLocal = rotateLocalPoint(
            geoPointToLocalPoint(point: secondCorner, center: center),
            rotationDegrees: -normalizedRotation
        )

        return EllipseGeometry(
            center: center,
            radiusXMeters: max(abs(firstLocal.xMeters), abs(secondLocal.xMeters)),
            radiusYMeters: max(abs(firstLocal.yMeters), abs(secondLocal.yMeters)),
            rotationDegrees: normalizedRotation
        )
    }

    static func fromRenderPoints(_ points: [GeoPoint]) -> EllipseGeometry {
        guard !points.isEmpty else {
            return EllipseGeometry(center: GeoPoint(latitude: 0, longitude: 0), radiusXMeters: 0, radiusYMeters: 0, rotationDegrees: 0)
        }

        return fromCorners(
            firstCorner: GeoPoint(
                latitude: points.map(\.latitude).min() ?? 0,
                longitude: points.map(\.longitude).min() ?? 0
            ),
            secondCorner: GeoPoint(
                latitude: points.map(\.latitude).max() ?? 0,
                longitude: points.map(\.longitude).max() ?? 0
            )
        )
    }
}

enum DrawingGeometry: Equatable, Sendable, Codable {
    case pointList([GeoPoint])
    case singlePoint(GeoPoint)
    case rectangle(RectangleGeometry)
    case ellipse(EllipseGeometry)

    private enum CodingKeys: String, CodingKey {
        case type
        case point
        case points
        case center
        case halfWidthMeters
        case halfHeightMeters
        case radiusXMeters
        case radiusYMeters
        case rotationDegrees
    }

    private enum GeometryType: String, Codable {
        case pointList = "point_list"
        case singlePoint = "single_point"
        case rectangle
        case ellipse
    }

    func renderPoints() -> [GeoPoint] {
        switch self {
        case let .pointList(points):
            points
        case let .singlePoint(point):
            [point]
        case let .rectangle(geometry):
            geometry.renderPoints()
        case let .ellipse(geometry):
            geometry.renderPoints()
        }
    }

    func translatedBy(deltaLatitude: Double, deltaLongitude: Double) -> DrawingGeometry {
        switch self {
        case let .pointList(points):
            .pointList(points.map { $0.translatedBy(deltaLatitude: deltaLatitude, deltaLongitude: deltaLongitude) })
        case let .singlePoint(point):
            .singlePoint(point.translatedBy(deltaLatitude: deltaLatitude, deltaLongitude: deltaLongitude))
        case let .rectangle(geometry):
            .rectangle(geometry.translatedBy(deltaLatitude: deltaLatitude, deltaLongitude: deltaLongitude))
        case let .ellipse(geometry):
            .ellipse(geometry.translatedBy(deltaLatitude: deltaLatitude, deltaLongitude: deltaLongitude))
        }
    }

    var pointList: [GeoPoint]? {
        guard case let .pointList(points) = self else {
            return nil
        }
        return points
    }

    var rectangle: RectangleGeometry? {
        guard case let .rectangle(geometry) = self else {
            return nil
        }
        return geometry
    }

    var ellipse: EllipseGeometry? {
        guard case let .ellipse(geometry) = self else {
            return nil
        }
        return geometry
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(GeometryType.self, forKey: .type) {
        case .pointList:
            self = .pointList(try container.decode([GeoPoint].self, forKey: .points))
        case .singlePoint:
            self = .singlePoint(try container.decode(GeoPoint.self, forKey: .point))
        case .rectangle:
            self = .rectangle(
                RectangleGeometry(
                    center: try container.decode(GeoPoint.self, forKey: .center),
                    halfWidthMeters: try container.decode(Double.self, forKey: .halfWidthMeters),
                    halfHeightMeters: try container.decode(Double.self, forKey: .halfHeightMeters),
                    rotationDegrees: try container.decode(Double.self, forKey: .rotationDegrees)
                )
            )
        case .ellipse:
            self = .ellipse(
                EllipseGeometry(
                    center: try container.decode(GeoPoint.self, forKey: .center),
                    radiusXMeters: try container.decode(Double.self, forKey: .radiusXMeters),
                    radiusYMeters: try container.decode(Double.self, forKey: .radiusYMeters),
                    rotationDegrees: try container.decode(Double.self, forKey: .rotationDegrees)
                )
            )
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .pointList(points):
            try container.encode(GeometryType.pointList, forKey: .type)
            try container.encode(points, forKey: .points)
        case let .singlePoint(point):
            try container.encode(GeometryType.singlePoint, forKey: .type)
            try container.encode(point, forKey: .point)
        case let .rectangle(geometry):
            try container.encode(GeometryType.rectangle, forKey: .type)
            try container.encode(geometry.center, forKey: .center)
            try container.encode(geometry.halfWidthMeters, forKey: .halfWidthMeters)
            try container.encode(geometry.halfHeightMeters, forKey: .halfHeightMeters)
            try container.encode(geometry.rotationDegrees, forKey: .rotationDegrees)
        case let .ellipse(geometry):
            try container.encode(GeometryType.ellipse, forKey: .type)
            try container.encode(geometry.center, forKey: .center)
            try container.encode(geometry.radiusXMeters, forKey: .radiusXMeters)
            try container.encode(geometry.radiusYMeters, forKey: .radiusYMeters)
            try container.encode(geometry.rotationDegrees, forKey: .rotationDegrees)
        }
    }
}

func drawingGeometry(for featureType: DrawingFeatureType, points: [GeoPoint]) -> DrawingGeometry {
    switch featureType {
    case .poi:
        .singlePoint(points.first ?? GeoPoint(latitude: 0, longitude: 0))
    case .rectangle:
        .rectangle(RectangleGeometry.fromRenderPoints(points))
    case .ellipse:
        .ellipse(EllipseGeometry.fromRenderPoints(points))
    case .line, .polygon:
        .pointList(points)
    }
}

private struct ShapeLocalPoint {
    let xMeters: Double
    let yMeters: Double
}

private let ellipseSegments = 48
private let metersPerDegreeLatitude = 111_320.0
private let minimumEllipseRadiusMeters = 1e-6
private let minimumRotateHandleOffsetMeters = 48.0
private let rotateHandleOffsetScale = 0.35

private func midpoint(_ first: GeoPoint, _ second: GeoPoint) -> GeoPoint {
    GeoPoint(
        latitude: (first.latitude + second.latitude) / 2.0,
        longitude: (first.longitude + second.longitude) / 2.0
    )
}

private func geoPointToLocalPoint(point: GeoPoint, center: GeoPoint) -> ShapeLocalPoint {
    ShapeLocalPoint(
        xMeters: (point.longitude - center.longitude) * metersPerDegreeLongitude(center.latitude),
        yMeters: (point.latitude - center.latitude) * metersPerDegreeLatitude
    )
}

private func localPointToGeoPoint(center: GeoPoint, localPoint: ShapeLocalPoint) -> GeoPoint {
    GeoPoint(
        latitude: center.latitude + (localPoint.yMeters / metersPerDegreeLatitude),
        longitude: center.longitude + (localPoint.xMeters / metersPerDegreeLongitude(center.latitude))
    )
}

private func rotateLocalPoint(_ localPoint: ShapeLocalPoint, rotationDegrees: Double) -> ShapeLocalPoint {
    let theta = rotationDegrees * .pi / 180.0
    return ShapeLocalPoint(
        xMeters: (localPoint.xMeters * cos(theta)) - (localPoint.yMeters * sin(theta)),
        yMeters: (localPoint.xMeters * sin(theta)) + (localPoint.yMeters * cos(theta))
    )
}

private func metersPerDegreeLongitude(_ latitude: Double) -> Double {
    metersPerDegreeLatitude * cos(latitude * .pi / 180.0)
}

private func normalizeRotationDegrees(_ rotationDegrees: Double) -> Double {
    let normalized = rotationDegrees.truncatingRemainder(dividingBy: 360.0)
    return normalized < 0 ? normalized + 360.0 : normalized
}

private func rotationDegreesForTopHandle(center: GeoPoint, handlePoint: GeoPoint) -> Double? {
    let localPoint = geoPointToLocalPoint(point: handlePoint, center: center)
    if abs(localPoint.xMeters) <= minimumEllipseRadiusMeters,
       abs(localPoint.yMeters) <= minimumEllipseRadiusMeters {
        return nil
    }

    let vectorAngleDegrees = atan2(localPoint.yMeters, localPoint.xMeters) * 180.0 / .pi
    return normalizeRotationDegrees(vectorAngleDegrees - 90.0)
}
