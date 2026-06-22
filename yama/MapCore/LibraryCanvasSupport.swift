import Foundation

struct LibraryOfflineRegionSource: Equatable, Sendable {
    let regionID: String?
    let sourceRegionID: String?
    let sourceRegionName: String?

    init(
        regionID: String? = nil,
        sourceRegionID: String? = nil,
        sourceRegionName: String? = nil
    ) {
        self.regionID = regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionID = sourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionName = sourceRegionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

struct LibraryCanvasRow: Equatable {
    let regionID: String
    let regionDisplayLabel: String
    let updatedAtEpochMilliseconds: Int64
    let canvas: SavedCanvas
}

struct LibraryRegionGroup<Item: Equatable>: Equatable {
    let regionID: String
    let regionDisplayLabel: String
    let items: [Item]
}

struct PendingLibraryCanvasNavigation: Equatable {
    let request: LibraryCanvasOpenPayload
    let currentRegionID: String
    let currentSavedCanvases: [SavedCanvas]
}

enum LibraryCanvasOpenDecision: Equatable {
    case navigate(LibraryCanvasOpenPayload)
    case promptToSave(PendingLibraryCanvasNavigation, saveName: String)
    case showError(String)
}

func buildLibraryOfflineRegionSources(
    offlineRegions: [OfflineRegionListItem]
) -> [LibraryOfflineRegionSource] {
    offlineRegions.map { region in
        let metadata = parseOfflineRegionMetadata(region.metadataJSON)
        return LibraryOfflineRegionSource(
            regionID: metadata.regionID ?? region.id,
            sourceRegionID: metadata.sourceRegionID ?? region.sourceRegionID,
            sourceRegionName: metadata.sourceRegionName
        )
    }
}

func buildLibraryRegionLabels(
    availableRegionsRoot: NavRegion?,
    offlineSources: [LibraryOfflineRegionSource]
) -> [String: String] {
    var labelsByID: [String: String] = [:]

    flattenNavRegions(availableRegionsRoot).forEach { region in
        let normalizedRegionID = region.id.normalizedOrNil
        guard let normalizedRegionID else {
            return
        }
        labelsByID[normalizedRegionID] = labelsByID[normalizedRegionID] ?? region.name.normalizedOrNil ?? normalizedRegionID
    }

    offlineSources.forEach { source in
        let regionID = source.regionID?.normalizedOrNil
        let sourceRegionID = source.sourceRegionID?.normalizedOrNil
        let displayLabel = source.sourceRegionName?.normalizedOrNil ?? sourceRegionID ?? regionID
        guard let displayLabel else {
            return
        }
        if let sourceRegionID {
            labelsByID[sourceRegionID] = labelsByID[sourceRegionID] ?? displayLabel
        }
        if let regionID {
            labelsByID[regionID] = labelsByID[regionID] ?? displayLabel
        }
    }

    return labelsByID
}

func resolveLibraryRegionDisplayLabel(
    regionID: String,
    regionLabelsByID: [String: String]
) -> String {
    guard let normalizedRegionID = regionID.normalizedOrNil else {
        return "Unknown region"
    }
    return regionLabelsByID[normalizedRegionID]?.normalizedOrNil ?? normalizedRegionID
}

func buildCanvasLibraryGroups(
    canvases: [SavedCanvas],
    regionLabelsByID: [String: String]
) -> [LibraryRegionGroup<LibraryCanvasRow>] {
    let buckets = Dictionary(grouping: canvases) { canvas in
        canvas.regionID.normalizedOrNil ?? ""
    }

    return buckets.map { regionID, bucketItems in
        let regionDisplayLabel = resolveLibraryRegionDisplayLabel(regionID: regionID, regionLabelsByID: regionLabelsByID)
        return LibraryRegionGroup(
            regionID: regionID,
            regionDisplayLabel: regionDisplayLabel,
            items: bucketItems
                .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
                .map { canvas in
                    LibraryCanvasRow(
                        regionID: regionID,
                        regionDisplayLabel: regionDisplayLabel,
                        updatedAtEpochMilliseconds: canvas.updatedAtEpochMilliseconds,
                        canvas: canvas
                    )
                }
        )
    }
    .sorted {
        let leftLabel = $0.regionDisplayLabel.lowercased()
        let rightLabel = $1.regionDisplayLabel.lowercased()
        if leftLabel != rightLabel {
            return leftLabel < rightLabel
        }
        return $0.regionID.lowercased() < $1.regionID.lowercased()
    }
}

func resolveLibraryCanvasOpenDecision(
    savedCanvas: SavedCanvas,
    requestToken: Int,
    currentRegionID: String?,
    drawingCanvasSession: DrawingCanvasSessionState,
    currentSavedCanvases: [SavedCanvas],
    canOpenTargetRegion: Bool
) -> LibraryCanvasOpenDecision {
    guard canOpenTargetRegion else {
        return .showError("Plan region not available in app.")
    }

    let request = LibraryCanvasOpenPayload(
        requestToken: requestToken,
        regionID: savedCanvas.regionID,
        canvasID: savedCanvas.id,
        canvasName: drawingNameDisplayValue(savedCanvas.name)
    )

    let shouldGateRegionChange = currentRegionID != nil &&
        currentRegionID != savedCanvas.regionID &&
        hasUnsavedCanvasChanges(drawingCanvasSession: drawingCanvasSession, savedCanvases: currentSavedCanvases)

    guard shouldGateRegionChange, let currentRegionID else {
        return .navigate(request)
    }

    return .promptToSave(
        PendingLibraryCanvasNavigation(
            request: request,
            currentRegionID: currentRegionID,
            currentSavedCanvases: currentSavedCanvases
        ),
        saveName: resolveCanvasCloseDialogPrefillName(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: currentSavedCanvases
        )
    )
}

func resolveCanvasResolvedMapOpenAction(
    _ action: ResolvedMapSceneOpenAction?
) -> LibraryCanvasOpenPayload? {
    guard case let .openCanvas(payload) = action else {
        return nil
    }
    return payload
}

func shouldConsumeImportedGeoJSONResolvedOpenAction(
    _ action: ResolvedMapSceneOpenAction?
) -> Bool {
    if case .openImportedGeoJSON = action {
        return true
    }
    return false
}

private func flattenNavRegions(_ root: NavRegion?) -> [NavRegion] {
    guard let root else {
        return []
    }

    var flattened: [NavRegion] = []
    func visit(_ region: NavRegion) {
        flattened.append(region)
        region.subRegions.forEach(visit)
    }
    visit(root)
    return flattened
}

private extension String {
    var normalizedOrNil: String? {
        trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }

    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
