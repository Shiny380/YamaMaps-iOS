import Foundation

struct CanvasExportContext: Identifiable {
    let id = UUID()
    let drawings: [MapDrawing]
    let metadata: ExportableCanvasMetadata
    let selectedDrawingID: String?
    let availableScopes: [ExportScope]
    let hasActiveStroke: Bool

    var hasSelectedDrawing: Bool {
        selectedDrawingID != nil
    }

    func availableFormats(for scope: ExportScope) -> [DrawingExportFormat] {
        availableScopes == savedCanvasExportScopes()
            ? savedCanvasExportFormats()
            : drawingExportFormats(
                drawings: drawings,
                scope: scope,
                selectedDrawingID: selectedDrawingID
            )
    }
}

struct ExportedCanvasDocument: Identifiable {
    let id = UUID()
    let fileURL: URL
    let fileName: String
}

func buildDrawingSessionCanvasExportContext(
    drawings: [MapDrawing],
    regionID: String?,
    canvasName: String?,
    canvasNotes: String,
    canvasID: String?,
    selectedDrawingID: String?,
    hasActiveStroke: Bool,
    exportedAt: Date = Date()
) -> CanvasExportContext {
    CanvasExportContext(
        drawings: drawings,
        metadata: ExportableCanvasMetadata(
            regionID: regionID,
            canvasName: canvasName,
            canvasNotes: canvasNotes,
            canvasID: canvasID,
            exportedAt: canvasExportTimestamp(exportedAt)
        ),
        selectedDrawingID: selectedDrawingID,
        availableScopes: drawingSessionExportScopes(),
        hasActiveStroke: hasActiveStroke
    )
}

func buildSavedCanvasExportContext(
    _ savedCanvas: SavedCanvas,
    exportedAt: Date = Date()
) -> CanvasExportContext {
    CanvasExportContext(
        drawings: savedCanvas.drawings,
        metadata: ExportableCanvasMetadata(
            regionID: savedCanvas.regionID,
            canvasName: savedCanvas.name,
            canvasNotes: savedCanvas.notes,
            canvasID: savedCanvas.id,
            exportedAt: canvasExportTimestamp(exportedAt)
        ),
        selectedDrawingID: nil,
        availableScopes: savedCanvasExportScopes(),
        hasActiveStroke: false
    )
}

func buildCanvasExportDocument(
    context: CanvasExportContext,
    scope: ExportScope,
    format: DrawingExportFormat,
    fileName: String,
    recordingRepository: RecordingGPXRepository,
    exportedAt: Date = Date()
) throws -> ExportedCanvasDocument {
    let normalizedFileName = normalizeDrawingExportFileName(fileName, format: format)
    let temporaryURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
        .appendingPathComponent(normalizedFileName, isDirectory: false)
    let exportMetadata = context.metadata.exported(at: exportedAt)

    let fileContents: String
    switch format {
    case .geoJSON:
        fileContents = try DrawingGeoJSONExporter.buildGeoJSON(
            drawings: context.drawings,
            metadata: exportMetadata,
            scope: scope,
            selectedDrawingID: context.selectedDrawingID
        )
    case .gpx:
        let route = DrawingGPXExporter.buildRoute(
            drawings: context.drawings,
            metadata: exportMetadata,
            scope: scope,
            selectedDrawingID: context.selectedDrawingID,
            routeName: stripDrawingExportFileExtension(normalizedFileName),
            exportedAtEpochMilliseconds: Int64(exportedAt.timeIntervalSince1970 * 1_000)
        )
        fileContents = recordingRepository.exportRouteXML(route)
    }

    try CanvasDocumentIO.writeText(fileContents, to: temporaryURL)
    return ExportedCanvasDocument(fileURL: temporaryURL, fileName: normalizedFileName)
}

private func canvasExportTimestamp(_ date: Date) -> String {
    ISO8601DateFormatter().string(from: date)
}

private extension ExportableCanvasMetadata {
    func exported(at date: Date) -> ExportableCanvasMetadata {
        ExportableCanvasMetadata(
            regionID: regionID,
            canvasName: canvasName,
            canvasNotes: canvasNotes,
            canvasID: canvasID,
            exportedAt: canvasExportTimestamp(date)
        )
    }
}
