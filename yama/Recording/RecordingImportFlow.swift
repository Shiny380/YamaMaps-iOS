import Foundation

struct SharedGPXImportOutcome: SharedMapImportResult {
    let importedRecording: SavedRouteRecording
    let loadedRoute: RecordedRoute
    let routeStats: RecordedRouteStats
    let refreshedSavedRecordings: [SavedRouteRecording]?
    let usedFallbackRegionMetadata: Bool

    let kind: ExternalFileOpenKind = .gpx

    var importedItemName: String {
        importedRecording.name
    }

    var targetRegionID: String? {
        importedRecording.regionMetadata.regionID
    }

    var successDetailSuffix: String? {
        usedFallbackRegionMetadata ? "Region inferred from available regions." : nil
    }
}

struct ExternalGPXImportOutcome: SharedMapImportResult {
    let shared: SharedGPXImportOutcome
    let action: ExternalGPXImportAction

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

    var importedRecording: SavedRouteRecording {
        shared.importedRecording
    }

    var loadedRoute: RecordedRoute {
        shared.loadedRoute
    }

    var routeStats: RecordedRouteStats {
        shared.routeStats
    }

    var refreshedSavedRecordings: [SavedRouteRecording]? {
        shared.refreshedSavedRecordings
    }

    var usedFallbackRegionMetadata: Bool {
        shared.usedFallbackRegionMetadata
    }
}

enum ExternalGPXImportAction: Equatable {
    case showNow(DisplayedSavedRecording)
    case queuePending(PendingRouteDisplayRequest)
    case showError(String)
}

enum RecordingImportFlowError: Error, Equatable {
    case unableToOpenSelectedFile
    case couldNotLoadImportedRoute
}

func importGPXRecording(
    sourceURL: URL,
    currentUserID: String,
    activeRegionID: String?,
    rootAvailableRegion: NavRegion?,
    repository: RecordingGPXRepository
) throws -> SharedGPXImportOutcome {
    let fileDisplayName = CanvasDocumentIO.resolveDisplayName(sourceURL: sourceURL)
    let startedAccess = sourceURL.startAccessingSecurityScopedResource()
    defer {
        if startedAccess {
            sourceURL.stopAccessingSecurityScopedResource()
        }
    }

    guard let sourceData = try? Data(contentsOf: sourceURL) else {
        throw RecordingImportFlowError.unableToOpenSelectedFile
    }

    let imported = try repository.importRouteData(
        userID: currentUserID,
        sourceData: sourceData,
        fileDisplayName: fileDisplayName,
        availableRegionsRoot: rootAvailableRegion
    )
    guard let loadedRoute = repository.loadSavedRoute(imported.recording) else {
        throw RecordingImportFlowError.couldNotLoadImportedRoute
    }

    let routeStats = calculateRecordedRouteStats(loadedRoute)
    let refreshedSavedRecordings = activeRegionID
        .flatMap { imported.recording.regionMetadata.regionID == $0 ? repository.listSavedRecordings(userID: currentUserID, regionID: $0) : nil }

    return SharedGPXImportOutcome(
        importedRecording: imported.recording,
        loadedRoute: loadedRoute,
        routeStats: routeStats,
        refreshedSavedRecordings: refreshedSavedRecordings,
        usedFallbackRegionMetadata: imported.usedFallbackRegionMetadata
    )
}

func importExternalGPXRecording(
    sourceURL: URL,
    currentUserID: String,
    activeRegionID: String?,
    selectedTarget: SelectedMapTarget?,
    rootAvailableRegion: NavRegion?,
    offlineRegions: [OfflineRegionListItem],
    repository: RecordingGPXRepository,
    onOpenRegionByID: (String) -> RegionOpenByIDResult
) throws -> ExternalGPXImportOutcome {
    let shared = try importGPXRecording(
        sourceURL: sourceURL,
        currentUserID: currentUserID,
        activeRegionID: activeRegionID,
        rootAvailableRegion: rootAvailableRegion,
        repository: repository
    )
    let openResult = shared.importedRecording.regionMetadata.regionID.map(onOpenRegionByID)

    return ExternalGPXImportOutcome(
        shared: shared,
        action: resolveExternalGPXImportAction(
            savedRecording: shared.importedRecording,
            loadedRoute: shared.loadedRoute,
            selectedTarget: selectedTarget,
            openResult: openResult,
            offlineRegions: offlineRegions
        )
    )
}

func resolveExternalGPXImportAction(
    savedRecording: SavedRouteRecording,
    loadedRoute: RecordedRoute,
    selectedTarget: SelectedMapTarget?,
    openResult: RegionOpenByIDResult?,
    offlineRegions: [OfflineRegionListItem]
) -> ExternalGPXImportAction {
    guard let targetRegionID = savedRecording.regionMetadata.regionID?.trimmingCharacters(in: .whitespacesAndNewlines),
          !targetRegionID.isEmpty else {
        return .showError("Imported GPX region not available in app.")
    }

    let payload = RouteDisplayPayload(
        recordingID: savedRecording.id,
        regionID: targetRegionID,
        name: loadedRoute.name,
        pointCount: loadedRoute.points.count,
        startTrackingAfterDisplay: false
    )
    let displayed = DisplayedSavedRecording(
        recording: savedRecording,
        payload: payload,
        recordedDurationMilliseconds: loadedRoute.recordedDurationMilliseconds,
        stats: calculateRecordedRouteStats(loadedRoute),
        points: loadedRoute.points
    )

    switch openResult {
    case .online:
        if selectedTarget?.canonicalRegionID == targetRegionID {
            return .showNow(displayed)
        }
        return .queuePending(
            .awaitRecordingRegion(
                payload: payload,
                targetRegionID: targetRegionID
            )
        )
    case .offline:
        guard let targetOfflineRegionID = offlineRegions.first(where: { $0.sourceRegionID == targetRegionID })?.id else {
            return .showError("Imported GPX region not available in app.")
        }
        if selectedTarget?.offlineTarget?.offlineRegionID == targetOfflineRegionID {
            return .showNow(displayed)
        }
        return .queuePending(
            .awaitOfflineRegion(
                payload: payload,
                originOfflineRegionID: selectedTarget?.offlineTarget?.offlineRegionID,
                targetOfflineRegionID: targetOfflineRegionID
            )
        )
    case .unresolved, nil:
        return .showError("Imported GPX region not available in app.")
    }
}
