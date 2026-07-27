import Foundation
import Testing
@testable import yama

@MainActor
struct DrawingGeoJSONExporterTests {
    @Test func buildGeoJSONExportsLineAsLineString() throws {
        let geoJSON = try DrawingGeoJSONExporter.buildGeoJSON(
            drawings: [lineDrawing()],
            metadata: metadata(),
            scope: .entireCanvas
        )

        let feature = try #require(try singleFeature(geoJSON))
        let geometry = try #require(feature["geometry"] as? [String: Any])
        let properties = try #require(feature["properties"] as? [String: Any])
        let coordinates = try #require(geometry["coordinates"] as? [Any])

        #expect(geometry["type"] as? String == "LineString")
        #expect(coordinates.count == 2)
        #expect(properties["mode"] as? String == "LINE")
        #expect(properties["colorHex"] as? String == "#FF3B30")
    }

    @Test func buildGeoJSONExportsRectanglePolygonWithShapeParams() throws {
        let geoJSON = try DrawingGeoJSONExporter.buildGeoJSON(
            drawings: [rectangleDrawing()],
            metadata: metadata(),
            scope: .entireCanvas
        )

        let feature = try #require(try singleFeature(geoJSON))
        let geometry = try #require(feature["geometry"] as? [String: Any])
        let properties = try #require(feature["properties"] as? [String: Any])
        let shapeParams = try #require(properties["shapeParams"] as? [String: Any])

        #expect(geometry["type"] as? String == "Polygon")
        #expect(shapeParams["halfWidthMeters"] as? Double == 120)
        #expect(shapeParams["halfHeightMeters"] as? Double == 60)
        #expect(shapeParams["rotationDegrees"] as? Double == 18)
    }

    @Test func buildGeoJSONSelectedDrawingScopeExportsExactlyOneFeature() throws {
        let geoJSON = try DrawingGeoJSONExporter.buildGeoJSON(
            drawings: [lineDrawing(), polygonDrawing()],
            metadata: metadata(),
            scope: .selectedDrawing,
            selectedDrawingID: "2"
        )

        let object = try jsonObject(geoJSON)
        let features = try #require(object["features"] as? [[String: Any]])
        let feature = try #require(features.first)
        let properties = try #require(feature["properties"] as? [String: Any])

        #expect(features.count == 1)
        #expect(feature["id"] as? String == "2")
        #expect(properties["name"] as? String == "Lookout loop")
        #expect(properties["notes"] as? String == "Steep drop on east side")
    }

    @Test func buildGeoJSONIncludesTopLevelMetadataAndMeasurements() throws {
        let geoJSON = try DrawingGeoJSONExporter.buildGeoJSON(
            drawings: [lineDrawing()],
            metadata: metadata(),
            scope: .entireCanvas
        )

        let object = try jsonObject(geoJSON)
        let metadata = try #require(object["metadata"] as? [String: Any])
        let feature = try #require(try singleFeature(geoJSON))
        let properties = try #require(feature["properties"] as? [String: Any])
        let measurements = try #require(properties["measurements"] as? [String: Any])

        #expect(metadata["regionId"] as? String == "region-42")
        #expect(metadata["canvasName"] as? String == "Survey notes")
        #expect(metadata["canvasId"] as? String == "canvas-7")
        #expect(metadata["scope"] as? String == "entire_canvas")
        #expect(measurements.keys.contains("lineDistanceMeters"))
        #expect(properties["canvasId"] == nil)
        #expect(properties["canvasName"] == nil)
    }

    @Test func buildPrivateCloudGeoJSONOmitsCanvasID() throws {
        let geoJSON = try DrawingGeoJSONBridge.buildPrivateCloudGeoJSON(
            from: savedCanvas(),
            exportedAt: "2026-04-22T12:00:00Z"
        )

        let object = try jsonObject(geoJSON)
        let metadata = try #require(object["metadata"] as? [String: Any])

        #expect(metadata["regionId"] as? String == "region-42")
        #expect(metadata["canvasName"] as? String == "Survey notes")
        #expect(metadata["notes"] as? String == "creek by fence")
        #expect(metadata["scope"] as? String == "entire_canvas")
        #expect(metadata["canvasId"] == nil)
    }
}

private func singleFeature(_ geoJSON: String) throws -> [String: Any]? {
    let object = try jsonObject(geoJSON)
    return (object["features"] as? [[String: Any]])?.first
}

private func jsonObject(_ geoJSON: String) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: Data(geoJSON.utf8)) as? [String: Any])
}

private func metadata() -> ExportableCanvasMetadata {
    ExportableCanvasMetadata(
        regionID: "region-42",
        canvasName: "Survey notes",
        canvasNotes: "creek by fence",
        canvasID: "canvas-7",
        exportedAt: "2026-04-22T12:00:00Z"
    )
}

private func savedCanvas() -> SavedCanvas {
    SavedCanvas(
        id: "canvas-7",
        userID: "user-1",
        regionID: "region-42",
        info: CanvasInfo(title: "Survey notes", notes: "creek by fence"),
        createdAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 2,
        drawings: [lineDrawing()]
    )
}

private func lineDrawing() -> MapDrawing {
    MapDrawing(
        id: "1",
        featureType: .line,
        points: [
            GeoPoint(latitude: -37.1234, longitude: 144.9876),
            GeoPoint(latitude: -37.2234, longitude: 145.0876)
        ],
        info: CanvasInfo(title: "Fence line", notes: "Follow creek edge")
    )
}

private func polygonDrawing() -> MapDrawing {
    MapDrawing(
        id: "2",
        featureType: .polygon,
        points: [
            GeoPoint(latitude: -37.0, longitude: 145.0),
            GeoPoint(latitude: -37.1, longitude: 145.1),
            GeoPoint(latitude: -37.2, longitude: 145.0)
        ],
        color: .green,
        info: CanvasInfo(title: "Lookout loop", notes: "Steep drop on east side")
    )
}

private func rectangleDrawing() -> MapDrawing {
    MapDrawing(
        id: "3",
        featureType: .rectangle,
        geometry: .rectangle(
            RectangleGeometry(
                center: GeoPoint(latitude: -37.2, longitude: 145.2),
                halfWidthMeters: 120,
                halfHeightMeters: 60,
                rotationDegrees: 18
            )
        )
    )
}
