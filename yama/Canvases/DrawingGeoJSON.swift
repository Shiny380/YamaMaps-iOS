import Foundation

struct ImportedCanvasPayload: Equatable, Sendable {
    let drawings: [MapDrawing]
    let canvasName: String
    let canvasNotes: String
    let regionID: String
    let skippedFeatureCount: Int

    var info: CanvasInfo {
        CanvasInfo(title: canvasName, notes: canvasNotes)
    }
}

enum GeoJSONImportError: Error, Equatable, LocalizedError {
    case invalidGeoJSONFile
    case unsupportedTopLevelType
    case missingFeaturesArray
    case missingRegionID
    case regionNotAvailable
    case noSupportedDrawings

    var errorDescription: String? {
        switch self {
        case .invalidGeoJSONFile:
            "Invalid GeoJSON file."
        case .unsupportedTopLevelType:
            "Only GeoJSON FeatureCollection files can be imported."
        case .missingFeaturesArray:
            "GeoJSON file is missing a features array."
        case .missingRegionID:
            "GeoJSON import requires metadata.regionId."
        case .regionNotAvailable:
            "Imported GeoJSON region not available in app."
        case .noSupportedDrawings:
            "No supported GeoJSON drawings were found."
        }
    }
}

enum GeoJSONExportError: Error, Equatable {
    case selectedDrawingRequired
    case selectedDrawingUnavailable
    case invalidGeometry
}

enum DrawingGeoJSONExporter {
    static func buildGeoJSON(
        drawings: [MapDrawing],
        metadata: ExportableCanvasMetadata,
        scope: ExportScope,
        selectedDrawingID: String? = nil
    ) throws -> String {
        let drawingsToExport: [MapDrawing]
        switch scope {
        case .selectedDrawing:
            guard let selectedDrawingID else {
                throw GeoJSONExportError.selectedDrawingRequired
            }
            drawingsToExport = drawings.filter { $0.id == selectedDrawingID }
            guard !drawingsToExport.isEmpty else {
                throw GeoJSONExportError.selectedDrawingUnavailable
            }
        case .entireCanvas:
            drawingsToExport = drawings
        }

        let featureCollection: [String: Any] = [
            "type": "FeatureCollection",
            "metadata": buildMetadata(metadata: metadata, scope: scope),
            "features": try drawingsToExport.map { try buildFeature($0) }
        ]

        let data = try JSONSerialization.data(withJSONObject: featureCollection, options: [.prettyPrinted, .sortedKeys])
        guard let json = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        return json
    }

    private static func buildMetadata(metadata: ExportableCanvasMetadata, scope: ExportScope) -> [String: Any] {
        var dictionary: [String: Any] = [
            "exportedAt": metadata.exportedAt,
            "scope": scope.metadataValue
        ]
        if let regionID = metadata.regionID { dictionary["regionId"] = regionID }
        if let canvasName = metadata.canvasName { dictionary["canvasName"] = canvasName }
        if let canvasNotes = metadata.canvasNotes { dictionary["notes"] = canvasNotes }
        if let canvasID = metadata.canvasID { dictionary["canvasId"] = canvasID }
        return dictionary
    }

    private static func buildFeature(_ drawing: MapDrawing) throws -> [String: Any] {
        [
            "type": "Feature",
            "id": drawing.id,
            "geometry": try buildGeometry(drawing),
            "properties": buildProperties(drawing)
        ]
    }

    private static func buildGeometry(_ drawing: MapDrawing) throws -> [String: Any] {
        switch drawing.featureType {
        case .poi:
            let points = drawing.geometry.renderPoints()
            let point: GeoPoint?
            if let singlePoint = drawing.geometry.singlePoint {
                point = singlePoint
            } else if points.count == 1 {
                point = points[0]
            } else {
                point = nil
            }
            guard let point else {
                throw GeoJSONExportError.invalidGeometry
            }
            return [
                "type": "Point",
                "coordinates": coordinateArray(point)
            ]
        case .line:
            let renderPoints = drawing.geometry.renderPoints()
            guard renderPoints.count >= 2 else {
                throw GeoJSONExportError.invalidGeometry
            }
            return [
                "type": "LineString",
                "coordinates": renderPoints.map { coordinateArray($0) }
            ]
        case .polygon, .rectangle, .ellipse:
            let renderPoints = drawing.geometry.renderPoints()
            guard renderPoints.count >= 3 else {
                throw GeoJSONExportError.invalidGeometry
            }
            return [
                "type": "Polygon",
                "coordinates": [closePolygonRing(renderPoints).map { coordinateArray($0) }]
            ]
        }
    }

    private static func buildProperties(_ drawing: MapDrawing) -> [String: Any] {
        var properties: [String: Any] = [
            "mode": drawing.featureType.geoJSONMode,
            "colorHex": drawing.color.hex,
            "measurements": buildMeasurements(drawing.measurements)
        ]

        if let name = drawing.info.title, !name.isEmpty {
            properties["name"] = name
        }
        if !drawing.info.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            properties["notes"] = drawing.info.notes
        }

        switch drawing.geometry {
        case let .rectangle(geometry):
            properties["shapeParams"] = [
                "center": coordinateArray(geometry.center),
                "halfWidthMeters": geometry.halfWidthMeters,
                "halfHeightMeters": geometry.halfHeightMeters,
                "rotationDegrees": geometry.rotationDegrees
            ]
        case let .ellipse(geometry):
            properties["shapeParams"] = [
                "center": coordinateArray(geometry.center),
                "radiusXMeters": geometry.radiusXMeters,
                "radiusYMeters": geometry.radiusYMeters,
                "rotationDegrees": geometry.rotationDegrees
            ]
        case .singlePoint, .pointList:
            break
        }

        return properties
    }

    private static func buildMeasurements(_ measurements: DrawingMeasurements) -> [String: Any] {
        var payload: [String: Any] = [:]
        if let lineDistanceMeters = measurements.lineDistanceMeters {
            payload["lineDistanceMeters"] = lineDistanceMeters
        }
        if let perimeterMeters = measurements.perimeterMeters {
            payload["perimeterMeters"] = perimeterMeters
        }
        return payload
    }

    private static func closePolygonRing(_ points: [GeoPoint]) -> [GeoPoint] {
        guard let first = points.first, let last = points.last, first != last else {
            return points
        }
        return points + [first]
    }

    private static func coordinateArray(_ point: GeoPoint) -> [Double] {
        [point.longitude, point.latitude]
    }
}

enum DrawingGeoJSONBridge {
    static func buildPrivateCloudGeoJSON(
        from canvas: SavedCanvas,
        exportedAt: String
    ) throws -> String {
        try DrawingGeoJSONExporter.buildGeoJSON(
            drawings: canvas.drawings,
            metadata: ExportableCanvasMetadata(
                regionID: canvas.regionID,
                canvasName: canvas.name,
                canvasNotes: canvas.notes,
                canvasID: nil,
                exportedAt: exportedAt
            ),
            scope: .entireCanvas
        )
    }

    static func importRemotePrivateGeoJSON(
        _ geoJSON: String,
        fallbackRegionID: String?
    ) throws -> ImportedCanvasPayload {
        try DrawingGeoJSONImporter.parseGeoJSON(
            geoJSON,
            fileDisplayName: nil,
            fallbackRegionID: fallbackRegionID
        )
    }

    static func importPublishedGeoJSON(
        _ geoJSON: String,
        fallbackRegionID: String?
    ) throws -> ImportedCanvasPayload {
        try DrawingGeoJSONImporter.parseGeoJSON(
            geoJSON,
            fileDisplayName: nil,
            fallbackRegionID: fallbackRegionID
        )
    }
}

enum DrawingGeoJSONImporter {
    static func parseGeoJSON(
        _ geoJSON: String,
        fileDisplayName: String?
    ) throws -> ImportedCanvasPayload {
        try parseGeoJSON(
            geoJSON,
            fileDisplayName: fileDisplayName,
            fallbackRegionID: nil
        )
    }

    static func parseGeoJSON(
        _ geoJSON: String,
        fileDisplayName: String?,
        fallbackRegionID: String?
    ) throws -> ImportedCanvasPayload {
        let rawObject: Any
        do {
            rawObject = try JSONSerialization.jsonObject(with: Data(geoJSON.utf8))
        } catch {
            throw GeoJSONImportError.invalidGeoJSONFile
        }

        guard let featureCollection = rawObject as? [String: Any] else {
            throw GeoJSONImportError.invalidGeoJSONFile
        }
        guard (featureCollection["type"] as? String) == "FeatureCollection" else {
            throw GeoJSONImportError.unsupportedTopLevelType
        }
        guard let features = featureCollection["features"] as? [Any] else {
            throw GeoJSONImportError.missingFeaturesArray
        }

        let metadata = featureCollection["metadata"] as? [String: Any]
        guard let regionID = stringValue(metadata?["regionId"])?.trimmedNonEmpty
            ?? fallbackRegionID?.trimmedNonEmpty else {
            throw GeoJSONImportError.missingRegionID
        }

        let canvasName = stringValue(metadata?["canvasName"])?.trimmedNonEmpty
            ?? importedCanvasName(from: fileDisplayName)
            ?? "Imported canvas"
        let canvasNotes = stringValue(metadata?["notes"]) ?? ""

        var drawings: [MapDrawing] = []
        var skippedFeatureCount = 0

        for feature in features {
            guard let dictionary = feature as? [String: Any], let drawing = importFeature(dictionary) else {
                skippedFeatureCount += 1
                continue
            }
            drawings.append(drawing)
        }

        guard !drawings.isEmpty else {
            throw GeoJSONImportError.noSupportedDrawings
        }

        return ImportedCanvasPayload(
            drawings: drawings,
            canvasName: canvasName,
            canvasNotes: canvasNotes,
            regionID: regionID,
            skippedFeatureCount: skippedFeatureCount
        )
    }

    private static func importFeature(_ feature: [String: Any]) -> MapDrawing? {
        guard (feature["type"] as? String) == "Feature",
              let drawingID = stringValue(feature["id"])?.trimmedNonEmpty,
              let geometry = feature["geometry"] as? [String: Any] else {
            return nil
        }

        let properties = feature["properties"] as? [String: Any]
        switch geometry["type"] as? String {
        case "Point":
            return importPoint(drawingID: drawingID, geometry: geometry, properties: properties)
        case "LineString":
            return importLineString(drawingID: drawingID, geometry: geometry, properties: properties)
        case "Polygon":
            return importPolygon(drawingID: drawingID, geometry: geometry, properties: properties)
        default:
            return nil
        }
    }

    private static func importPoint(
        drawingID: String,
        geometry: [String: Any],
        properties: [String: Any]?
    ) -> MapDrawing? {
        guard modeString(from: properties) == "POI",
              let point = parseGeoPoint(geometry["coordinates"]) else {
            return nil
        }

        return MapDrawing(
            id: drawingID,
            featureType: .poi,
            geometry: .singlePoint(point),
            color: resolveDrawingColor(properties),
            info: resolveDrawingInfo(properties)
        )
    }

    private static func importLineString(
        drawingID: String,
        geometry: [String: Any],
        properties: [String: Any]?
    ) -> MapDrawing? {
        guard let points = parsePointArray(geometry["coordinates"]), points.count >= 2 else {
            return nil
        }

        switch modeString(from: properties) {
        case "HAND", "ERASER":
            return nil
        default:
            return MapDrawing(
                id: drawingID,
                featureType: .line,
                geometry: .pointList(points),
                color: resolveDrawingColor(properties),
                info: resolveDrawingInfo(properties)
            )
        }
    }

    private static func importPolygon(
        drawingID: String,
        geometry: [String: Any],
        properties: [String: Any]?
    ) -> MapDrawing? {
        guard let rings = geometry["coordinates"] as? [Any],
              let firstRing = rings.first,
              let ringPoints = parsePointArray(firstRing)?.droppingDuplicateClosingPoint(),
              ringPoints.count >= 3 else {
            return nil
        }

        let requestedMode = modeString(from: properties)
        let resolvedGeometry: DrawingGeometry
        switch requestedMode {
        case "RECTANGLE":
            resolvedGeometry = parseRectangleGeometry(properties) ?? .pointList(ringPoints)
        case "ELLIPSE":
            resolvedGeometry = parseEllipseGeometry(properties) ?? .pointList(ringPoints)
        default:
            resolvedGeometry = .pointList(ringPoints)
        }

        let featureType: DrawingFeatureType
        switch resolvedGeometry {
        case .rectangle:
            featureType = .rectangle
        case .ellipse:
            featureType = .ellipse
        case .pointList:
            featureType = .polygon
        case .singlePoint:
            featureType = .poi
        }

        return MapDrawing(
            id: drawingID,
            featureType: featureType,
            geometry: resolvedGeometry,
            color: resolveDrawingColor(properties),
            info: resolveDrawingInfo(properties)
        )
    }

    private static func parseRectangleGeometry(_ properties: [String: Any]?) -> DrawingGeometry? {
        guard let shapeParams = properties?["shapeParams"] as? [String: Any],
              let center = parseGeoPoint(shapeParams["center"]),
              let halfWidthMeters = finiteDouble(shapeParams["halfWidthMeters"]),
              let halfHeightMeters = finiteDouble(shapeParams["halfHeightMeters"]),
              let rotationDegrees = finiteDouble(shapeParams["rotationDegrees"]),
              halfWidthMeters > 0,
              halfHeightMeters > 0 else {
            return nil
        }

        return .rectangle(
            RectangleGeometry(
                center: center,
                halfWidthMeters: halfWidthMeters,
                halfHeightMeters: halfHeightMeters,
                rotationDegrees: rotationDegrees
            )
        )
    }

    private static func parseEllipseGeometry(_ properties: [String: Any]?) -> DrawingGeometry? {
        guard let shapeParams = properties?["shapeParams"] as? [String: Any],
              let center = parseGeoPoint(shapeParams["center"]),
              let radiusXMeters = finiteDouble(shapeParams["radiusXMeters"]),
              let radiusYMeters = finiteDouble(shapeParams["radiusYMeters"]),
              let rotationDegrees = finiteDouble(shapeParams["rotationDegrees"]),
              radiusXMeters > 0,
              radiusYMeters > 0 else {
            return nil
        }

        return .ellipse(
            EllipseGeometry(
                center: center,
                radiusXMeters: radiusXMeters,
                radiusYMeters: radiusYMeters,
                rotationDegrees: rotationDegrees
            )
        )
    }

    private static func resolveDrawingColor(_ properties: [String: Any]?) -> DrawingColor {
        guard let importedHex = stringValue(properties?["colorHex"]),
              let normalizedHex = normalizeHexColor(importedHex),
              isValidHexColor(normalizedHex) else {
            return .red
        }

        return DrawingColor.fromHex(normalizedHex)
    }

    private static func resolveDrawingInfo(_ properties: [String: Any]?) -> CanvasInfo {
        CanvasInfo(
            title: stringValue(properties?["name"])?.trimmedNonEmpty,
            notes: stringValue(properties?["notes"]) ?? ""
        )
    }

    private static func parsePointArray(_ rawCoordinates: Any?) -> [GeoPoint]? {
        guard let coordinates = rawCoordinates as? [Any] else {
            return nil
        }

        var points: [GeoPoint] = []
        for coordinate in coordinates {
            guard let point = parseGeoPoint(coordinate) else {
                return nil
            }
            points.append(point)
        }
        return points
    }

    private static func parseGeoPoint(_ rawCoordinate: Any?) -> GeoPoint? {
        guard let coordinate = rawCoordinate as? [Any], coordinate.count >= 2,
              let longitude = finiteDouble(coordinate[0]),
              let latitude = finiteDouble(coordinate[1]) else {
            return nil
        }

        return GeoPoint(latitude: latitude, longitude: longitude)
    }

    private static func modeString(from properties: [String: Any]?) -> String? {
        stringValue(properties?["mode"])?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func finiteDouble(_ rawValue: Any?) -> Double? {
        switch rawValue {
        case let value as Double where value.isFinite:
            return value
        case let value as NSNumber:
            let resolved = value.doubleValue
            return resolved.isFinite ? resolved : nil
        default:
            return nil
        }
    }

    private static func normalizeHexColor(_ value: String) -> String? {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "#", with: "")
            .uppercased()
        guard normalized.count == 6 || normalized.count == 8 else {
            return nil
        }
        return "#\(normalized)"
    }

    private static func isValidHexColor(_ value: String) -> Bool {
        value.range(of: "^#[0-9A-F]{6}([0-9A-F]{2})?$", options: .regularExpression) != nil
    }

    private static func importedCanvasName(from fileDisplayName: String?) -> String? {
        let stripped = stripGeoJSONFileExtension(fileDisplayName ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? nil : stripped
    }
}

private func stringValue(_ rawValue: Any?) -> String? {
    rawValue as? String
}

private extension DrawingFeatureType {
    var geoJSONMode: String {
        switch self {
        case .poi:
            "POI"
        case .line:
            "LINE"
        case .polygon:
            "POLYGON"
        case .rectangle:
            "RECTANGLE"
        case .ellipse:
            "ELLIPSE"
        }
    }
}

private extension DrawingGeometry {
    var singlePoint: GeoPoint? {
        guard case let .singlePoint(point) = self else {
            return nil
        }
        return point
    }
}

private extension Array where Element == GeoPoint {
    func droppingDuplicateClosingPoint() -> [GeoPoint] {
        guard count >= 2, first == last else {
            return self
        }
        return Array(dropLast())
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
