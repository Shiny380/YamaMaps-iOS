import Foundation

struct GeoPoint: Equatable, Sendable, Codable {
    let latitude: Double
    let longitude: Double

    func translatedBy(deltaLatitude: Double, deltaLongitude: Double) -> GeoPoint {
        GeoPoint(
            latitude: latitude + deltaLatitude,
            longitude: longitude + deltaLongitude
        )
    }
}

enum DrawingToolMode: String, Equatable, Sendable, Codable {
    case hand
    case poi
    case line
    case polygon
    case rectangle
    case ellipse
    case eraser

    var featureType: DrawingFeatureType? {
        switch self {
        case .hand, .eraser:
            nil
        case .poi:
            .poi
        case .line:
            .line
        case .polygon:
            .polygon
        case .rectangle:
            .rectangle
        case .ellipse:
            .ellipse
        }
    }
}

enum DrawingFeatureType: String, Equatable, Sendable, Codable {
    case poi
    case line
    case polygon
    case rectangle
    case ellipse
}

struct DrawingColor: Equatable, Sendable, Codable {
    let hex: String
    let displayNameOverride: String?

    init(hex: String, displayNameOverride: String? = nil) {
        let trimmedHex = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        self.hex = trimmedHex.isEmpty ? "#FF3B30" : trimmedHex.uppercased()
        self.displayNameOverride = displayNameOverride?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
    }

    var displayName: String {
        displayNameOverride ?? Self.presetDisplayNameByHex[hex] ?? hex
    }

    static let red = DrawingColor(hex: "#FF3B30")
    static let yellow = DrawingColor(hex: "#FFD60A")
    static let green = DrawingColor(hex: "#34C759")
    static let blue = DrawingColor(hex: "#0A84FF")
    static let black = DrawingColor(hex: "#1C1C1E")
    static let white = DrawingColor(hex: "#FFFFFF")

    static let options: [DrawingColor] = [.red, .yellow, .green, .blue, .black, .white]

    static func fromHex(_ hex: String, displayName: String? = nil) -> DrawingColor {
        let normalized = DrawingColor(hex: hex, displayNameOverride: displayName)
        return options.first(where: { $0.hex.caseInsensitiveCompare(normalized.hex) == .orderedSame })
            ?? normalized
    }

    private static let presetDisplayNameByHex: [String: String] = [
        red.hex: "Red",
        yellow.hex: "Yellow",
        green.hex: "Green",
        blue.hex: "Blue",
        black.hex: "Black",
        white.hex: "White"
    ]
}

struct CanvasInfo: Equatable, Sendable, Codable {
    let title: String?
    let notes: String

    init(title: String? = nil, notes: String = "") {
        self.title = title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.notes = notes
    }

    var isEmpty: Bool {
        title == nil && notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct DrawingMeasurements: Equatable, Sendable, Codable {
    let lineDistanceMeters: Double?
    let perimeterMeters: Double?
    let poiElevationMeters: Double?

    init(
        lineDistanceMeters: Double? = nil,
        perimeterMeters: Double? = nil,
        poiElevationMeters: Double? = nil
    ) {
        self.lineDistanceMeters = lineDistanceMeters
        self.perimeterMeters = perimeterMeters
        self.poiElevationMeters = poiElevationMeters
    }

    static func from(featureType: DrawingFeatureType, geometry: DrawingGeometry) -> DrawingMeasurements {
        switch featureType {
        case .poi:
            DrawingMeasurements()
        case .line:
            DrawingMeasurements(lineDistanceMeters: drawingLineDistanceMeters(geometry.renderPoints()))
        case .polygon:
            DrawingMeasurements(perimeterMeters: closedPerimeterMeters(geometry.renderPoints()))
        case .rectangle:
            DrawingMeasurements(
                perimeterMeters: geometry.rectangle?.perimeterMeters
            )
        case .ellipse:
            DrawingMeasurements(
                perimeterMeters: geometry.ellipse.map(ellipsePerimeterMeters)
            )
        }
    }
}

func formatMeasurementElevation(_ meters: Double) -> String {
    String(format: "%.0f m", meters)
}

func segmentDistanceMeters(_ first: GeoPoint, _ second: GeoPoint) -> Double {
    let latitudeMeters = (second.latitude - first.latitude) * 111_320.0
    let averageLatitudeRadians = ((first.latitude + second.latitude) / 2.0) * .pi / 180.0
    let longitudeMeters = (second.longitude - first.longitude) * 111_320.0 * cos(averageLatitudeRadians)
    return sqrt((latitudeMeters * latitudeMeters) + (longitudeMeters * longitudeMeters))
}

struct MapDrawing: Equatable, Sendable, Codable {
    let id: String
    let featureType: DrawingFeatureType
    let geometry: DrawingGeometry
    let color: DrawingColor
    let info: CanvasInfo
    let measurements: DrawingMeasurements

    enum CodingKeys: String, CodingKey {
        case id
        case featureType
        case geometry
        case color
        case info
        case measurements
    }

    init(
        id: String,
        featureType: DrawingFeatureType,
        geometry: DrawingGeometry,
        color: DrawingColor = .red,
        info: CanvasInfo = CanvasInfo(),
        measurements: DrawingMeasurements? = nil
    ) {
        self.id = id
        self.featureType = featureType
        self.geometry = geometry
        self.color = color
        self.info = info
        self.measurements = measurements ?? DrawingMeasurements.from(featureType: featureType, geometry: geometry)
    }

    init(
        id: String,
        featureType: DrawingFeatureType,
        points: [GeoPoint],
        color: DrawingColor = .red,
        info: CanvasInfo = CanvasInfo()
    ) {
        self.init(
            id: id,
            featureType: featureType,
            geometry: drawingGeometry(for: featureType, points: points),
            color: color,
            info: info
        )
    }

    var points: [GeoPoint] {
        geometry.renderPoints()
    }

    var name: String {
        info.title ?? ""
    }

    var notes: String {
        info.notes
    }

    func recalculatingMeasurements() -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: featureType,
            geometry: geometry,
            color: color,
            info: info,
            measurements: DrawingMeasurements.from(featureType: featureType, geometry: geometry)
        )
    }

    func withPoiElevationMeters(_ elevationMeters: Double?) -> MapDrawing {
        MapDrawing(
            id: id,
            featureType: featureType,
            geometry: geometry,
            color: color,
            info: info,
            measurements: DrawingMeasurements(
                lineDistanceMeters: measurements.lineDistanceMeters,
                perimeterMeters: measurements.perimeterMeters,
                poiElevationMeters: elevationMeters
            )
        )
    }

    func withUpdatedShape(
        featureType: DrawingFeatureType? = nil,
        geometry: DrawingGeometry? = nil,
        color: DrawingColor? = nil,
        refreshMeasurements: Bool = true
    ) -> MapDrawing {
        let updated = MapDrawing(
            id: id,
            featureType: featureType ?? self.featureType,
            geometry: geometry ?? self.geometry,
            color: color ?? self.color,
            info: info,
            measurements: measurements
        )
        return refreshMeasurements ? updated.recalculatingMeasurements() : updated
    }

    var pointListGeometry: [GeoPoint]? {
        geometry.pointList
    }

    var isParametricShape: Bool {
        geometry.rectangle != nil || geometry.ellipse != nil
    }

    func parametricEditHandles() -> [DrawingEditHandle] {
        if let rectangle = geometry.rectangle {
            return RectangleCornerHandle.allCases.map { corner in
                DrawingEditHandle(
                    target: .rectangleCorner(drawingID: id, corner: corner),
                    point: rectangle.point(for: corner)
                )
            } + [
                DrawingEditHandle(
                    target: .shapeRotateHandle(drawingID: id),
                    point: rectangle.rotateHandlePoint()
                )
            ]
        }

        if let ellipse = geometry.ellipse {
            return [
                DrawingEditHandle(
                    target: .ellipseCenter(drawingID: id),
                    point: ellipse.center
                )
            ] + EllipseAxis.allCases.map { axis in
                DrawingEditHandle(
                    target: .ellipseAxisHandle(drawingID: id, axis: axis),
                    point: ellipse.point(for: axis)
                )
            } + [
                DrawingEditHandle(
                    target: .shapeRotateHandle(drawingID: id),
                    point: ellipse.rotateHandlePoint()
                )
            ]
        }

        return []
    }

    func parametricRotationConnector() -> (GeoPoint, GeoPoint)? {
        if let rectangle = geometry.rectangle {
            return (rectangle.topAnchorPoint(), rectangle.rotateHandlePoint())
        }
        if let ellipse = geometry.ellipse {
            return (ellipse.topAnchorPoint(), ellipse.rotateHandlePoint())
        }
        return nil
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        featureType = try container.decode(DrawingFeatureType.self, forKey: .featureType)
        geometry = try container.decode(DrawingGeometry.self, forKey: .geometry)
        color = try container.decodeIfPresent(DrawingColor.self, forKey: .color) ?? .red
        info = try container.decodeIfPresent(CanvasInfo.self, forKey: .info) ?? CanvasInfo()
        measurements = try container.decodeIfPresent(DrawingMeasurements.self, forKey: .measurements)
            ?? DrawingMeasurements.from(featureType: featureType, geometry: geometry)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(featureType, forKey: .featureType)
        try container.encode(geometry, forKey: .geometry)
        try container.encode(color, forKey: .color)
        try container.encode(info, forKey: .info)
        try container.encode(measurements, forKey: .measurements)
    }
}

struct DrawingHistorySnapshot: Equatable, Sendable, Codable {
    let undoHistory: [[MapDrawing]]
    let redoHistory: [[MapDrawing]]

    init(undoHistory: [[MapDrawing]] = [], redoHistory: [[MapDrawing]] = []) {
        self.undoHistory = undoHistory
        self.redoHistory = redoHistory
    }
}

struct ActiveEditTransaction: Equatable, Sendable {
    let drawingID: String
    let target: DrawingHitTarget
    let historyRecorded: Bool

    init(drawingID: String, target: DrawingHitTarget, historyRecorded: Bool = false) {
        self.drawingID = drawingID
        self.target = target
        self.historyRecorded = historyRecorded
    }
}

struct ContinuedDrawingSession: Equatable, Sendable {
    let sourceDrawingID: String
}

enum DrawingHitTarget: Equatable, Sendable {
    case drawingBody(drawingID: String)
    case vertex(drawingID: String, vertexIndex: Int)
    case segment(drawingID: String, segmentIndex: Int)
    case endpoint(drawingID: String, endpointIndex: Int)
    case rectangleCorner(drawingID: String, corner: RectangleCornerHandle)
    case ellipseCenter(drawingID: String)
    case ellipseAxisHandle(drawingID: String, axis: EllipseAxis)
    case shapeRotateHandle(drawingID: String)
    case locationPuck

    var drawingID: String? {
        switch self {
        case let .drawingBody(drawingID),
             let .ellipseCenter(drawingID),
             let .shapeRotateHandle(drawingID):
            drawingID
        case let .vertex(drawingID, _),
             let .segment(drawingID, _),
             let .endpoint(drawingID, _),
             let .rectangleCorner(drawingID, _),
             let .ellipseAxisHandle(drawingID, _):
            drawingID
        case .locationPuck:
            nil
        }
    }
}

struct DrawingEditHandle: Equatable, Sendable {
    let target: DrawingHitTarget
    let point: GeoPoint
}

struct SnapFeatureReference: Equatable, Sendable {
    let sourceID: String
    let sourceLayerID: String?
    let featureID: String?
    let coordinateHash: String?
    let stableID: String
}

struct PathSnapAnchor: Equatable, Sendable {
    let featureReference: SnapFeatureReference
    let layerID: String
    let sourceGeometry: [GeoPoint]
    let snappedPoint: GeoPoint
    let segmentIndex: Int
    let segmentT: Double
    let distanceAlongLineMeters: Double
    let tapDistancePixels: Double
}

private func drawingLineDistanceMeters(_ points: [GeoPoint]) -> Double? {
    guard points.count >= 2 else {
        return nil
    }

    return zip(points, points.dropFirst()).reduce(0.0) { total, pair in
        total + segmentDistanceMeters(pair.0, pair.1)
    }
}

private func closedPerimeterMeters(_ points: [GeoPoint]) -> Double? {
    guard points.count >= 3 else {
        return nil
    }

    let closedPoints = points + [points[0]]
    return zip(closedPoints, closedPoints.dropFirst()).reduce(0.0) { total, pair in
        total + segmentDistanceMeters(pair.0, pair.1)
    }
}

private func ellipsePerimeterMeters(_ geometry: EllipseGeometry) -> Double {
    let semiMajorAxis = max(geometry.radiusXMeters, geometry.radiusYMeters)
    let semiMinorAxis = min(geometry.radiusXMeters, geometry.radiusYMeters)
    guard semiMajorAxis > 0, semiMinorAxis > 0 else {
        return 0
    }

    let h = pow(semiMajorAxis - semiMinorAxis, 2) / pow(semiMajorAxis + semiMinorAxis, 2)
    return .pi * (semiMajorAxis + semiMinorAxis) * (1.0 + ((3.0 * h) / (10.0 + sqrt(4.0 - (3.0 * h)))))
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
