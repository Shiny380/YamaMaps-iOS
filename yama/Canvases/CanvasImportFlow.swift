import Foundation

struct SharedGeoJSONImportOutcome: Equatable, SharedMapImportResult {
    let importedPayload: ImportedCanvasPayload
    let savedCanvas: SavedCanvas
    let refreshedSavedCanvases: [SavedCanvas]?

    let kind: ExternalFileOpenKind = .geoJSON

    var importedItemName: String {
        savedCanvas.name
    }

    var targetRegionID: String? {
        importedPayload.regionID
    }

    var successDetailSuffix: String? {
        guard importedPayload.skippedFeatureCount > 0 else {
            return nil
        }
        let featureLabel = importedPayload.skippedFeatureCount == 1 ? "feature" : "features"
        return "Skipped \(importedPayload.skippedFeatureCount) \(featureLabel)."
    }
}

struct ExternalGeoJSONImportOutcome: Equatable, SharedMapImportResult {
    let shared: SharedGeoJSONImportOutcome
    let followupMessage: String?

    var kind: ExternalFileOpenKind {
        shared.kind
    }

    var importedItemName: String {
        shared.importedItemName
    }

    var targetRegionID: String? {
        shared.targetRegionID
    }

    var successDetailSuffix: String? {
        shared.successDetailSuffix
    }

    var importedPayload: ImportedCanvasPayload {
        shared.importedPayload
    }

    var savedCanvas: SavedCanvas {
        shared.savedCanvas
    }

    var refreshedSavedCanvases: [SavedCanvas]? {
        shared.refreshedSavedCanvases
    }
}

func resolveImportedCanvasPayloadRegion(
    _ payload: ImportedCanvasPayload,
    planRegionResolver: PlanRegionResolver
) throws -> ImportedCanvasPayload {
    guard let regionID = planRegionResolver.resolve(
        storedRegionID: payload.regionID,
        drawings: payload.drawings
    ) else {
        throw GeoJSONImportError.regionNotAvailable
    }
    return ImportedCanvasPayload(
        drawings: payload.drawings,
        canvasName: payload.canvasName,
        canvasNotes: payload.canvasNotes,
        regionID: regionID,
        skippedFeatureCount: payload.skippedFeatureCount
    )
}

func importSharedGeoJSONCanvas(
    sourceURL: URL,
    activeRegionID: String?,
    planRegionResolver: PlanRegionResolver,
    onImportGeoJSONCanvas: (ImportedCanvasPayload) throws -> SavedCanvas,
    onLoadSavedCanvases: ((String) throws -> [SavedCanvas])? = nil
) throws -> SharedGeoJSONImportOutcome {
    let geoJSON = try CanvasDocumentIO.readText(from: sourceURL)
    let imported = try DrawingGeoJSONImporter.parseGeoJSON(
        geoJSON,
        fileDisplayName: CanvasDocumentIO.resolveDisplayName(sourceURL: sourceURL)
    )
    let resolvedImported = try resolveImportedCanvasPayloadRegion(
        imported,
        planRegionResolver: planRegionResolver
    )
    let savedCanvas = try onImportGeoJSONCanvas(resolvedImported)

    let refreshedSavedCanvases: [SavedCanvas]?
    if resolvedImported.regionID == activeRegionID {
        refreshedSavedCanvases = try onLoadSavedCanvases?(resolvedImported.regionID)
    } else {
        refreshedSavedCanvases = nil
    }

    return SharedGeoJSONImportOutcome(
        importedPayload: resolvedImported,
        savedCanvas: savedCanvas,
        refreshedSavedCanvases: refreshedSavedCanvases
    )
}

func importGeoJSONCanvas(
    sourceURL: URL,
    activeRegionID: String?,
    planRegionResolver: PlanRegionResolver,
    onImportGeoJSONCanvas: (ImportedCanvasPayload) throws -> SavedCanvas,
    onLoadSavedCanvases: ((String) throws -> [SavedCanvas])? = nil,
    onOpenRegionByID: (String) -> RegionOpenByIDResult
) throws -> ExternalGeoJSONImportOutcome {
    let shared = try importSharedGeoJSONCanvas(
        sourceURL: sourceURL,
        activeRegionID: activeRegionID,
        planRegionResolver: planRegionResolver,
        onImportGeoJSONCanvas: onImportGeoJSONCanvas,
        onLoadSavedCanvases: onLoadSavedCanvases
    )
    let openResult = shared.importedPayload.regionID == activeRegionID
        ? nil
        : onOpenRegionByID(shared.importedPayload.regionID)
    let importAction = resolveExternalGeoJSONImportAction(
        targetRegionID: shared.importedPayload.regionID,
        activeCanvasRegionID: activeRegionID,
        openResult: openResult
    )

    let followupMessage: String?
    if case let .showError(message) = importAction {
        followupMessage = message
    } else {
        followupMessage = nil
    }

    return ExternalGeoJSONImportOutcome(
        shared: shared,
        followupMessage: followupMessage
    )
}
