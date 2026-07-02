import Foundation

struct ExportedRecordingDocument: Identifiable {
    let id = UUID()
    let fileURL: URL
    let fileName: String
}

func resolveRecordingExportFileName(_ recording: SavedRouteRecording) -> String {
    let backingFileName = recording.backingFileURL.lastPathComponent
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if !backingFileName.isEmpty {
        return backingFileName
    }
    return "\(recording.name).gpx"
}

func buildRecordingExportDocument(
    _ recording: SavedRouteRecording,
    repository: RecordingGPXRepository,
    fileName: String? = nil
) throws -> ExportedRecordingDocument {
    let resolvedFileName = resolveRequestedRecordingExportFileName(fileName, recording: recording)
    let temporaryURL = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString, isDirectory: true)
        .appendingPathComponent(resolvedFileName, isDirectory: false)

    try repository.exportRecording(recording, to: temporaryURL)
    return ExportedRecordingDocument(fileURL: temporaryURL, fileName: resolvedFileName)
}

private func resolveRequestedRecordingExportFileName(
    _ requestedFileName: String?,
    recording: SavedRouteRecording
) -> String {
    let trimmedRequestedFileName = requestedFileName?
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if let trimmedRequestedFileName, !trimmedRequestedFileName.isEmpty {
        return trimmedRequestedFileName
    }
    return resolveRecordingExportFileName(recording)
}
