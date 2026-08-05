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
            planRegionResolver: resolver(exactRegionIDs: ["region-2"]),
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

    @Test func importGeoJSONCanvasRecoversStaleRegionBeforeSaving() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let repository = CanvasRepository(rootDirectoryURL: tempDirectory)
        let sourceURL = tempDirectory.appendingPathComponent("external.geojson")
        try CanvasDocumentIO.writeText(sampleGeoJSON(regionID: "old-region", canvasName: "Imported ridge"), to: sourceURL)

        let outcome = try importGeoJSONCanvas(
            sourceURL: sourceURL,
            activeRegionID: "region-1",
            planRegionResolver: resolver(candidates: [
                region("region-2", north: -36.9, east: 145.2, south: -37.2, west: 144.9)
            ]),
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
            onOpenRegionByID: { regionID in
                #expect(regionID == "region-2")
                return .online
            }
        )

        let savedCanvases = try repository.loadCanvases(userID: "user-1", regionID: "region-2")
        #expect(savedCanvases.count == 1)
        #expect(outcome.importedPayload.regionID == "region-2")
        #expect(outcome.savedCanvas == savedCanvases[0])
        #expect(outcome.followupMessage == nil)
    }

    @Test func importGeoJSONCanvasRejectsUnresolvableRegionBeforeSaving() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let sourceURL = tempDirectory.appendingPathComponent("external.geojson")
        try CanvasDocumentIO.writeText(sampleGeoJSON(regionID: "old-region", canvasName: "Imported ridge"), to: sourceURL)
        var saveCallCount = 0

        #expect(throws: GeoJSONImportError.regionNotAvailable) {
            try importGeoJSONCanvas(
                sourceURL: sourceURL,
                activeRegionID: "region-1",
                planRegionResolver: resolver(),
                onImportGeoJSONCanvas: { _ in
                    saveCallCount += 1
                    throw CocoaError(.fileWriteUnknown)
                },
                onOpenRegionByID: { _ in .unresolved }
            )
        }

        #expect(saveCallCount == 0)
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
            planRegionResolver: resolver(exactRegionIDs: ["region-1"]),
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

private func resolver(
    exactRegionIDs: [String] = [],
    candidates: [MapRegionBoundsCandidate] = []
) -> PlanRegionResolver {
    PlanRegionResolver(
        exactRegionIDs: Dictionary(uniqueKeysWithValues: exactRegionIDs.map { ($0, $0) }),
        candidates: candidates
    )
}

private func region(
    _ regionID: String,
    north: Double,
    east: Double,
    south: Double,
    west: Double
) -> MapRegionBoundsCandidate {
    MapRegionBoundsCandidate(
        regionID: regionID,
        bounds: RegionBounds(north: north, east: east, south: south, west: west)
    )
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
