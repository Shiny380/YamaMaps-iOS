import Foundation
import Testing
@testable import yama

struct CanvasExportFlowTests {
    @Test func buildSavedCanvasExportContextMatchesLibraryGeoJSONRules() {
        let context = buildSavedCanvasExportContext(
            SavedCanvas(
                id: "canvas-7",
                userID: "user-1",
                regionID: "region-42",
                info: CanvasInfo(title: "Survey notes", notes: "creek by fence"),
                createdAtEpochMilliseconds: 10,
                updatedAtEpochMilliseconds: 20,
                drawings: [lineDrawing()]
            ),
            exportedAt: Date(timeIntervalSince1970: 1_713_787_200)
        )

        #expect(context.metadata.regionID == "region-42")
        #expect(context.metadata.canvasName == "Survey notes")
        #expect(context.metadata.canvasNotes == "creek by fence")
        #expect(context.metadata.canvasID == "canvas-7")
        #expect(context.availableScopes == [.entireCanvas])
        #expect(context.availableFormats(for: .entireCanvas) == [.geoJSON])
        #expect(context.selectedDrawingID == nil)
        #expect(!context.hasSelectedDrawing)
        #expect(!context.hasActiveStroke)
    }

    @Test func buildCanvasExportDocumentNormalizesNameAndRefreshesExportTimestamp() throws {
        let originalExportedAt = Date(timeIntervalSince1970: 1_713_787_200)
        let confirmedExportedAt = Date(timeIntervalSince1970: 1_713_873_600)
        let context = buildSavedCanvasExportContext(
            SavedCanvas(
                id: "canvas-7",
                userID: "user-1",
                regionID: "region-42",
                info: CanvasInfo(title: "Survey notes", notes: "creek by fence"),
                createdAtEpochMilliseconds: 10,
                updatedAtEpochMilliseconds: 20,
                drawings: [lineDrawing()]
            ),
            exportedAt: originalExportedAt
        )

        let document = try buildCanvasExportDocument(
            context: context,
            scope: .entireCanvas,
            format: .geoJSON,
            fileName: "  field-export  ",
            recordingRepository: RecordingGPXRepository(),
            exportedAt: confirmedExportedAt
        )
        defer {
            try? FileManager.default.removeItem(at: document.fileURL.deletingLastPathComponent())
        }

        #expect(document.fileName == "field-export.geojson")
        #expect(FileManager.default.fileExists(atPath: document.fileURL.path))

        let exportedText = try String(contentsOf: document.fileURL, encoding: .utf8)
        let object = try #require(JSONSerialization.jsonObject(with: Data(exportedText.utf8)) as? [String: Any])
        let metadata = try #require(object["metadata"] as? [String: Any])
        let features = try #require(object["features"] as? [[String: Any]])

        #expect(metadata["regionId"] as? String == "region-42")
        #expect(metadata["canvasName"] as? String == "Survey notes")
        #expect(metadata["notes"] as? String == "creek by fence")
        #expect(metadata["canvasId"] as? String == "canvas-7")
        #expect(metadata["scope"] as? String == "entire_canvas")
        #expect(metadata["exportedAt"] as? String == ISO8601DateFormatter().string(from: confirmedExportedAt))
        #expect(metadata["exportedAt"] as? String != ISO8601DateFormatter().string(from: originalExportedAt))
        #expect(features.count == 1)
    }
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
