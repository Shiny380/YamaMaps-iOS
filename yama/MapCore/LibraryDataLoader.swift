import Foundation

struct LibraryLocalLoadResult: Equatable, Sendable {
    let content: LibraryLoadedContent
    let regionLabelsByID: [String: String]
}

struct LibraryReconcileUpdate: Equatable, Sendable {
    let canvasGroups: [LibraryRegionGroup<LibraryCanvasRow>]
    let reconcileResult: GeoJSONSyncReconcileResult
}

protocol LibraryCanvasReconciling {
    func reconcileLibraryCanvases(userID: String) async throws -> GeoJSONSyncReconcileResult
}

extension GeoJSONSyncCoordinator: LibraryCanvasReconciling {}

func loadLibraryContent(
    userID: String,
    availableRegionsRoot: NavRegion?,
    offlineRegions: [OfflineRegionListItem]
) throws -> LibraryLoadedContent {
    try loadLocalLibraryContent(
        userID: userID,
        availableRegionsRoot: availableRegionsRoot,
        offlineRegions: offlineRegions
    ).content
}

func loadLocalLibraryContent(
    userID: String,
    availableRegionsRoot: NavRegion?,
    offlineRegions: [OfflineRegionListItem],
    canvasRepository: CanvasRepository = CanvasRepository(),
    recordingRepository: RecordingGPXRepository = RecordingGPXRepository()
) throws -> LibraryLocalLoadResult {
    let regionLabelsByID = buildLibraryRegionLabels(
        availableRegionsRoot: availableRegionsRoot,
        offlineSources: buildLibraryOfflineRegionSources(offlineRegions: offlineRegions)
    )
    let canvases = try canvasRepository.loadAllCanvases(userID: userID)
    let recordings = recordingRepository.listAllSavedRecordings(forUserID: userID)
    return buildLibraryLocalLoadResult(
        canvases: canvases,
        recordings: recordings,
        regionLabelsByID: regionLabelsByID
    )
}

func buildLibraryLocalLoadResult(
    canvases: [SavedCanvas],
    recordings: [SavedRouteRecording],
    regionLabelsByID: [String: String]
) -> LibraryLocalLoadResult {
    LibraryLocalLoadResult(
        content: LibraryLoadedContent(
            canvasGroups: buildCanvasLibraryGroups(canvases: canvases, regionLabelsByID: regionLabelsByID),
            recordingGroups: buildRecordingLibraryGroups(recordings: recordings, regionLabelsByID: regionLabelsByID)
        ),
        regionLabelsByID: regionLabelsByID
    )
}

func reconcileLibraryContent(
    userID: String,
    regionLabelsByID: [String: String],
    reconciler: any LibraryCanvasReconciling
) async throws -> LibraryReconcileUpdate {
    let reconcileResult = try await reconciler.reconcileLibraryCanvases(userID: userID)
    return LibraryReconcileUpdate(
        canvasGroups: buildCanvasLibraryGroups(canvases: reconcileResult.canvases, regionLabelsByID: regionLabelsByID),
        reconcileResult: reconcileResult
    )
}
