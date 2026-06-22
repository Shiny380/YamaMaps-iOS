import Foundation
import Testing
@testable import yama

struct DrawingGPXExporterTests {
    @Test func canExportSelectedDrawingAsGPXReturnsTrueForSelectedLineAndPolygon() {
        #expect(DrawingGPXExporter.canExportSelectedDrawingAsGPX(drawings: [gpxLineDrawing()], scope: .selectedDrawing, selectedDrawingID: "1"))
        #expect(DrawingGPXExporter.canExportSelectedDrawingAsGPX(drawings: [gpxPolygonDrawing()], scope: .selectedDrawing, selectedDrawingID: "2"))
        #expect(!DrawingGPXExporter.canExportSelectedDrawingAsGPX(drawings: [gpxLineDrawing()], scope: .entireCanvas, selectedDrawingID: "1"))
        #expect(!DrawingGPXExporter.canExportSelectedDrawingAsGPX(drawings: [gpxRectangleDrawing()], scope: .selectedDrawing, selectedDrawingID: "3"))
    }

    @Test func buildRoutePreservesLinePointOrder() {
        let route = DrawingGPXExporter.buildRoute(
            drawings: [gpxLineDrawing()],
            metadata: gpxMetadata(),
            scope: .selectedDrawing,
            selectedDrawingID: "1",
            routeName: "survey-area",
            exportedAtEpochMilliseconds: 1_700_000_000_000
        )

        #expect(route.points.count == 2)
        #expect(route.points[0].latitude == -37.1234)
        #expect(route.points[0].longitude == 144.9876)
        #expect(route.points[1].latitude == -37.2234)
        #expect(route.points[1].longitude == 145.0876)
        #expect(route.regionMetadata?.source == "drawing_export")
    }

    @Test func buildRouteClosesPolygonRing() {
        let route = DrawingGPXExporter.buildRoute(
            drawings: [gpxPolygonDrawing()],
            metadata: gpxMetadata(),
            scope: .selectedDrawing,
            selectedDrawingID: "2",
            routeName: "survey-area",
            exportedAtEpochMilliseconds: 1_700_000_000_000
        )

        #expect(route.points.count == 4)
        #expect(route.points.first?.latitude == route.points.last?.latitude)
        #expect(route.points.first?.longitude == route.points.last?.longitude)
    }

    @Test func saveRouteReusesRecordingGPXWriterForDrawingExport() throws {
        let directory = try drawingTemporaryDirectory()
        let repository = RecordingGPXRepository(filesDirectoryURL: directory)
        let route = DrawingGPXExporter.buildRoute(
            drawings: [gpxPolygonDrawing()],
            metadata: gpxMetadata(),
            scope: .selectedDrawing,
            selectedDrawingID: "2",
            routeName: "survey-area",
            exportedAtEpochMilliseconds: 1_700_000_000_000
        )

        let fileURL = try repository.saveRoute(userID: "user-1", route: route, requestedFileName: "survey-area")
        let gpx = try String(contentsOf: fileURL, encoding: .utf8)

        #expect(gpx.contains("<gpx"))
        #expect(gpx.contains("<trk>"))
        #expect(gpx.contains("<name>survey-area</name>"))
        #expect(gpx.contains("drawing_export"))
        #expect(gpx.components(separatedBy: "<trkpt ").count - 1 == 4)
    }
}

private func gpxMetadata() -> ExportableCanvasMetadata {
    ExportableCanvasMetadata(
        regionID: "region-42",
        canvasName: "Survey notes",
        exportedAt: "2026-04-22T12:00:00Z"
    )
}

private func gpxLineDrawing() -> MapDrawing {
    MapDrawing(
        id: "1",
        featureType: .line,
        points: [
            GeoPoint(latitude: -37.1234, longitude: 144.9876),
            GeoPoint(latitude: -37.2234, longitude: 145.0876)
        ]
    )
}

private func gpxPolygonDrawing() -> MapDrawing {
    MapDrawing(
        id: "2",
        featureType: .polygon,
        points: [
            GeoPoint(latitude: -37.0, longitude: 145.0),
            GeoPoint(latitude: -37.1, longitude: 145.1),
            GeoPoint(latitude: -37.2, longitude: 145.0)
        ]
    )
}

private func gpxRectangleDrawing() -> MapDrawing {
    MapDrawing(
        id: "3",
        featureType: .rectangle,
        geometry: .rectangle(
            RectangleGeometry(
                center: GeoPoint(latitude: -37.0, longitude: 145.0),
                halfWidthMeters: 10,
                halfHeightMeters: 5,
                rotationDegrees: 0
            )
        )
    )
}

private func drawingTemporaryDirectory() throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    return directory
}
