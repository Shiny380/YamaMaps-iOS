import Foundation

protocol SharedMapImportResult {
    var kind: ExternalFileOpenKind { get }
    var importedItemName: String { get }
    var targetRegionID: String? { get }
    var successDetailSuffix: String? { get }

    func successMessage(activeRegionID: String?) -> String
}

extension SharedMapImportResult {
    func successMessage(activeRegionID: String?) -> String {
        let summary = sharedMapImportSuccessSummary(
            importedItemName: importedItemName,
            targetRegionID: targetRegionID,
            activeRegionID: activeRegionID
        )
        guard let successDetailSuffix else {
            return summary
        }
        return "\(summary) \(successDetailSuffix)"
    }
}

func sharedMapImportSuccessSummary(
    importedItemName: String,
    targetRegionID: String?,
    activeRegionID: String?
) -> String {
    if targetRegionID == activeRegionID {
        return "Imported \(importedItemName)."
    }
    return "Imported \(importedItemName) into region \(targetRegionID ?? "")."
}

func sharedMapImportErrorMessage(_ error: Error, kind: ExternalFileOpenKind) -> String {
    switch kind {
    case .geoJSON:
        switch error {
        case let importError as GeoJSONImportError:
            return importError.errorDescription ?? "GeoJSON import failed."
        case CanvasDocumentIOError.unableToOpenSelectedFile:
            return "Unable to open the selected file."
        case CanvasDocumentIOError.unableToOpenExportDestination:
            return "GeoJSON import failed."
        default:
            return "GeoJSON import failed."
        }
    case .gpx:
        switch error {
        case RecordingGPXRepositoryError.noAvailableRegionContainsRoute:
            return "No available region contains route"
        case RecordingGPXRepositoryError.noValidTrackPoints:
            return "GPX file does not contain valid track points"
        case RecordingGPXRepositoryError.invalidGPXFile:
            return "Invalid GPX file"
        case RecordingGPXRepositoryError.recordingNotWritableForCurrentUser:
            return "Failed to import activity"
        case RecordingImportFlowError.unableToOpenSelectedFile:
            return "Unable to open the selected file."
        case RecordingImportFlowError.couldNotLoadImportedRoute:
            return "Failed to import activity"
        default:
            return "Failed to import activity"
        }
    }
}
