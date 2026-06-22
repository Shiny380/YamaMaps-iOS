import Foundation

enum DrawingGPXExporter {
    static func canExportSelectedDrawingAsGPX(
        drawings: [MapDrawing],
        scope: ExportScope,
        selectedDrawingID: String?
    ) -> Bool {
        scope == .selectedDrawing && selectedDrawing(drawings: drawings, selectedDrawingID: selectedDrawingID)?.supportsGPXExport == true
    }

    static func buildRoute(
        drawings: [MapDrawing],
        metadata: ExportableCanvasMetadata,
        scope: ExportScope,
        selectedDrawingID: String?,
        routeName: String,
        exportedAtEpochMilliseconds: Int64
    ) -> RecordedRoute {
        precondition(scope == .selectedDrawing, "GPX export only supports selected drawing scope.")
        guard let drawing = selectedDrawing(drawings: drawings, selectedDrawingID: selectedDrawingID) else {
            preconditionFailure("The selected drawing is no longer available for export.")
        }
        precondition(drawing.supportsGPXExport, "GPX export only supports line and polygon drawings.")

        let routePoints: [RecordedTrackPoint]
        switch drawing.featureType {
        case .line:
            routePoints = drawing.geometry.renderPoints().map {
                RecordedTrackPoint(
                    latitude: $0.latitude,
                    longitude: $0.longitude,
                    timeEpochMilliseconds: exportedAtEpochMilliseconds
                )
            }
        case .polygon:
            routePoints = closePolygonRing(drawing.geometry.renderPoints()).map {
                RecordedTrackPoint(
                    latitude: $0.latitude,
                    longitude: $0.longitude,
                    timeEpochMilliseconds: exportedAtEpochMilliseconds
                )
            }
        case .poi, .rectangle, .ellipse:
            preconditionFailure("Unsupported drawing type for GPX export: \(drawing.featureType)")
        }

        precondition(routePoints.count >= 2, "GPX export requires at least two points.")

        return RecordedRoute(
            name: routeName,
            exportedAtEpochMilliseconds: exportedAtEpochMilliseconds,
            recordedDurationMilliseconds: 0,
            points: routePoints,
            regionMetadata: metadata.recordingRegionMetadata
        )
    }

    private static func selectedDrawing(
        drawings: [MapDrawing],
        selectedDrawingID: String?
    ) -> MapDrawing? {
        guard let selectedDrawingID else {
            return nil
        }
        return drawings.first { $0.id == selectedDrawingID }
    }

    private static func closePolygonRing(_ points: [GeoPoint]) -> [GeoPoint] {
        precondition(points.count >= 3, "Polygon export requires at least three points.")
        guard let first = points.first, let last = points.last, first != last else {
            return points
        }
        return points + [first]
    }
}

private extension MapDrawing {
    var supportsGPXExport: Bool {
        featureType == .line || featureType == .polygon
    }
}

private extension ExportableCanvasMetadata {
    var recordingRegionMetadata: RecordingRegionMetadata? {
        guard regionID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ||
                canvasName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            return nil
        }

        return RecordingRegionMetadata(
            regionID: regionID,
            regionName: canvasName,
            regionSlug: nil,
            source: "drawing_export"
        )
    }
}
