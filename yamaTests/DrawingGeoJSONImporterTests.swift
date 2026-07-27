import Foundation
import Testing
@testable import yama

@MainActor
struct DrawingGeoJSONImporterTests {
    @Test func parseGeoJSONImportsExportedLineAsLine() throws {
        let payload = try DrawingGeoJSONImporter.parseGeoJSON(
            try DrawingGeoJSONExporter.buildGeoJSON(
                drawings: [importLineDrawing()],
                metadata: importMetadata(),
                scope: .entireCanvas
            ),
            fileDisplayName: "fallback.geojson"
        )

        let drawing = try #require(payload.drawings.first)
        #expect(drawing.id == "1")
        #expect(drawing.featureType == .line)
        #expect(drawing.points == importLineDrawing().points)
        #expect(drawing.info == importLineDrawing().info)
    }

    @Test func parseGeoJSONImportsRectanglePolygonWithRectangleMetadata() throws {
        let payload = try DrawingGeoJSONImporter.parseGeoJSON(
            try DrawingGeoJSONExporter.buildGeoJSON(
                drawings: [importRectangleDrawing()],
                metadata: importMetadata(),
                scope: .entireCanvas
            ),
            fileDisplayName: "fallback.geojson"
        )

        let drawing = try #require(payload.drawings.first)
        let geometry = try #require(drawing.geometry.rectangle)

        #expect(drawing.featureType == .rectangle)
        #expect(geometry == importRectangleDrawing().geometry.rectangle)
    }

    @Test func parseGeoJSONSkipsUnsupportedGeometryWithoutFailing() throws {
        let payload = try DrawingGeoJSONImporter.parseGeoJSON(
            """
            {
              "type": "FeatureCollection",
              "metadata": { "regionId": "region-42" },
              "features": [
                {
                  "type": "Feature",
                  "id": "bad-1",
                  "geometry": { "type": "MultiPoint", "coordinates": [] },
                  "properties": {}
                },
                {
                  "type": "Feature",
                  "id": "1",
                  "geometry": {
                    "type": "LineString",
                    "coordinates": [[145.0, -37.0], [145.1, -37.1]]
                  },
                  "properties": { "mode": "LINE", "colorHex": "#FF3B30" }
                }
              ]
            }
            """,
            fileDisplayName: "mixed.geojson"
        )

        #expect(payload.drawings.count == 1)
        #expect(payload.skippedFeatureCount == 1)
    }

    @Test func parseGeoJSONFallsBackToPolygonWhenShapeParamsInvalid() throws {
        let payload = try DrawingGeoJSONImporter.parseGeoJSON(
            """
            {
              "type": "FeatureCollection",
              "metadata": { "regionId": "region-42" },
              "features": [
                {
                  "type": "Feature",
                  "id": "rect-1",
                  "geometry": {
                    "type": "Polygon",
                    "coordinates": [[[145.0, -37.0], [145.1, -37.0], [145.1, -37.1], [145.0, -37.0]]]
                  },
                  "properties": {
                    "mode": "RECTANGLE",
                    "shapeParams": {
                      "center": [145.05, -37.05],
                      "halfWidthMeters": 0,
                      "halfHeightMeters": 10,
                      "rotationDegrees": 0
                    }
                  }
                }
              ]
            }
            """,
            fileDisplayName: "rect.geojson"
        )

        let drawing = try #require(payload.drawings.first)
        #expect(drawing.featureType == .polygon)
        #expect(drawing.pointListGeometry?.count == 3)
    }

    @Test func parseGeoJSONRequiresMetadataRegionID() {
        #expect(throws: GeoJSONImportError.missingRegionID) {
            try DrawingGeoJSONImporter.parseGeoJSON(
                """
                { "type": "FeatureCollection", "features": [] }
                """,
                fileDisplayName: "missing.geojson"
            )
        }
    }

    @Test func parseGeoJSONUsesFileDisplayNameFallbackAndCustomColor() throws {
        let payload = try DrawingGeoJSONImporter.parseGeoJSON(
            """
            {
              "type": "FeatureCollection",
              "metadata": { "regionId": "region-42" },
              "features": [
                {
                  "type": "Feature",
                  "id": "poi-1",
                  "geometry": { "type": "Point", "coordinates": [145.0, -37.0] },
                  "properties": {
                    "mode": "POI",
                    "colorHex": "#123ABC",
                    "name": "Lookout",
                    "notes": "North ridge"
                  }
                }
              ]
            }
            """,
            fileDisplayName: "fallback-name.geojson"
        )

        let drawing = try #require(payload.drawings.first)
        #expect(payload.canvasName == "fallback-name")
        #expect(drawing.color == DrawingColor.fromHex("#123ABC"))
        #expect(drawing.info == CanvasInfo(title: "Lookout", notes: "North ridge"))
    }

    @Test func importRemotePrivateGeoJSONUsesFallbackRegionID() throws {
        let payload = try DrawingGeoJSONBridge.importRemotePrivateGeoJSON(
            geoJSONMissingRegionID(),
            fallbackRegionID: "region-fallback"
        )

        #expect(payload.regionID == "region-fallback")
        #expect(payload.canvasName == "Cloud trail")
    }

    @Test func importPublishedGeoJSONUsesDefaultNameWhenMetadataNameMissing() throws {
        let payload = try DrawingGeoJSONBridge.importPublishedGeoJSON(
            geoJSONMissingRegionIDAndName(),
            fallbackRegionID: "region-published"
        )

        #expect(payload.regionID == "region-published")
        #expect(payload.canvasName == "Imported canvas")
    }
}

private func geoJSONMissingRegionID() -> String {
    """
    {
      "type": "FeatureCollection",
      "metadata": { "canvasName": "Cloud trail", "notes": "synced" },
      "features": [
        {
          "type": "Feature",
          "id": "line-1",
          "geometry": {
            "type": "LineString",
            "coordinates": [[145.0, -37.0], [145.1, -37.1]]
          },
          "properties": { "mode": "LINE", "colorHex": "#FF3B30" }
        }
      ]
    }
    """
}

private func geoJSONMissingRegionIDAndName() -> String {
    """
    {
      "type": "FeatureCollection",
      "metadata": {},
      "features": [
        {
          "type": "Feature",
          "id": "poi-1",
          "geometry": { "type": "Point", "coordinates": [145.0, -37.0] },
          "properties": { "mode": "POI", "colorHex": "#FF3B30" }
        }
      ]
    }
    """
}

private func importMetadata() -> ExportableCanvasMetadata {
    ExportableCanvasMetadata(regionID: "region-42", canvasName: "Imported", exportedAt: "2026-04-22T12:00:00Z")
}

private func importLineDrawing() -> MapDrawing {
    MapDrawing(
        id: "1",
        featureType: .line,
        points: [
            GeoPoint(latitude: -37.1234, longitude: 144.9876),
            GeoPoint(latitude: -37.2234, longitude: 145.0876)
        ],
        color: .green,
        info: CanvasInfo(title: "Fence line", notes: "Follow creek edge")
    )
}

private func importRectangleDrawing() -> MapDrawing {
    MapDrawing(
        id: "2",
        featureType: .rectangle,
        geometry: .rectangle(
            RectangleGeometry(
                center: GeoPoint(latitude: -37.2, longitude: 145.2),
                halfWidthMeters: 120,
                halfHeightMeters: 60,
                rotationDegrees: 18
            )
        ),
        color: .blue,
        info: CanvasInfo(title: "Survey box", notes: "Check access")
    )
}
