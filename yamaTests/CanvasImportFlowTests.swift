import Foundation
import Testing
@testable import yama

@MainActor
struct CanvasImportFlowTests {
    @Test func importSharedGeoJSONCanvasDoesNotApplyExternalOpenFollowup() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("external.geojson")
        try CanvasDocumentIO.writeText(sampleGeoJSON(regionID: "region-2", canvasName: "Imported ridge"), to: sourceURL)

        let outcome = try importSharedGeoJSONCanvas(
            sourceURL: sourceURL,
            activeRegionID: "region-1",
            onImportGeoJSONCanvas: { imported in
                try repository.saveCanvas(
                    userID: "user-1",
                    regionID: imported.regionID,
                    canvasID: nil,
                    name: imported.canvasName,
                    notes: imported.canvasNotes,
                    drawings: imported.drawings
                )
            }
        )

        let savedCanvases = try repository.loadCanvases(userID: "user-1", regionID: "region-2")
        #expect(savedCanvases.count == 1)
        #expect(outcome.savedCanvas == savedCanvases[0])
        #expect(outcome.refreshedSavedCanvases == nil)
        #expect(outcome.successMessage(activeRegionID: "region-1") == "Imported Imported ridge into region region-2.")
    }

    @Test func importGeoJSONCanvasSavesBeforeShowingUnavailableRegionFollowup() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("external.geojson")
        try CanvasDocumentIO.writeText(sampleGeoJSON(regionID: "region-2", canvasName: "Imported ridge"), to: sourceURL)

        let outcome = try importGeoJSONCanvas(
            sourceURL: sourceURL,
            activeRegionID: "region-1",
            onImportGeoJSONCanvas: { imported in
                try repository.saveCanvas(
                    userID: "user-1",
                    regionID: imported.regionID,
                    canvasID: nil,
                    name: imported.canvasName,
                    notes: imported.canvasNotes,
                    drawings: imported.drawings
                )
            },
            onOpenRegionByID: { _ in .unresolved }
        )

        let savedCanvases = try repository.loadCanvases(userID: "user-1", regionID: "region-2")
        #expect(savedCanvases.count == 1)
        #expect(savedCanvases[0].name == "Imported ridge")
        #expect(outcome.savedCanvas == savedCanvases[0])
        #expect(outcome.refreshedSavedCanvases == nil)
        #expect(outcome.successMessage(activeRegionID: "region-1") == "Imported Imported ridge into region region-2.")
        #expect(outcome.followupMessage == "Imported GeoJSON region not available in app.")
    }

    @Test func importGeoJSONCanvasOmitsFollowupWhenImportedRegionIsAlreadyActive() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("external.geojson")
        try CanvasDocumentIO.writeText(sampleGeoJSON(regionID: "region-1", canvasName: "Imported ridge"), to: sourceURL)

        let outcome = try importGeoJSONCanvas(
            sourceURL: sourceURL,
            activeRegionID: "region-1",
            onImportGeoJSONCanvas: { imported in
                try repository.saveCanvas(
                    userID: "user-1",
                    regionID: imported.regionID,
                    canvasID: nil,
                    name: imported.canvasName,
                    notes: imported.canvasNotes,
                    drawings: imported.drawings
                )
            },
            onLoadSavedCanvases: { regionID in
                try repository.loadCanvases(userID: "user-1", regionID: regionID)
            },
            onOpenRegionByID: { _ in .online }
        )

        #expect(outcome.savedCanvas.regionID == "region-1")
        #expect(outcome.refreshedSavedCanvases?.count == 1)
        #expect(outcome.refreshedSavedCanvases?.first?.name == "Imported ridge")
        #expect(outcome.successMessage(activeRegionID: "region-1") == "Imported Imported ridge.")
        #expect(outcome.followupMessage == nil)
    }
}

private func sampleGeoJSON(regionID: String, canvasName: String) throws -> String {
    try DrawingGeoJSONExporter.buildGeoJSON(
        drawings: [
            MapDrawing(
                id: "line-1",
                featureType: .line,
                points: [
                    GeoPoint(latitude: -37.0, longitude: 145.0),
                    GeoPoint(latitude: -37.1, longitude: 145.1)
                ],
                color: .red,
                info: CanvasInfo(title: "Fence line", notes: "")
            )
        ],
        metadata: ExportableCanvasMetadata(
            regionID: regionID,
            canvasName: canvasName,
            exportedAt: "2026-04-22T12:00:00Z"
        ),
        scope: .entireCanvas
    )
}
