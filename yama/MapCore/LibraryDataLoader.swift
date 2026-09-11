import Foundation

struct LibraryLocalLoadResult: Equatable, Sendable {
    let content: LibraryLoadedContent
    let regionLabelsByID: [String: String]
}

struct LibraryReconcileUpdate: Equatable, Sendable {
    let canvasGroups: [LibraryRegionGroup<LibraryCanvasRow>]
    let cloudOnlyPlanRows: [CloudOnlyPlanRow]
    let reconcileResult: GeoJSONSyncReconcileResult
}

protocol LibraryCanvasReconciling {
    func reconcileLibraryCanvases(
        userID: String,
        regionCandidates: [MapRegionBoundsCandidate]
    ) async throws -> GeoJSONSyncReconcileResult

    func cloudOnlyPlans(userID: String) throws -> [GeoJSONRemoteCacheEntry]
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
    let activitySyncStates = Dictionary(uniqueKeysWithValues: (try? ActivitySyncStore().allStates(userID: userID))?.map { ($0.recordingID, $0) } ?? [])
    let remoteCacheStore = GeoJSONRemoteCacheStore()
    let existingRemoteCache = (try? remoteCacheStore.load(userID: userID)) ?? .empty
    let refreshedRemoteCache = updatedGeoJSONRemoteCache(
        existing: existingRemoteCache,
        summaries: existingRemoteCache.entries.map(\.summary),
        candidates: geoJSONRegionBoundsCandidates(root: availableRegionsRoot)
    )
    if refreshedRemoteCache != existingRemoteCache {
        try? remoteCacheStore.save(refreshedRemoteCache, userID: userID)
    }
    return buildLibraryLocalLoadResult(
        canvases: canvases,
        recordings: recordings,
        regionLabelsByID: regionLabelsByID,
        activitySyncStates: activitySyncStates,
        cloudOnlyPlanRows: buildCloudOnlyPlanRows(
            cacheEntries: refreshedRemoteCache.entries,
            localCanvases: canvases,
            regionLabelsByID: regionLabelsByID
        )
    )
}

func buildLibraryLocalLoadResult(
    canvases: [SavedCanvas],
    recordings: [SavedRouteRecording],
    regionLabelsByID: [String: String],
    activitySyncStates: [String: ActivitySyncState] = [:],
    cloudOnlyPlanRows: [CloudOnlyPlanRow] = []
) -> LibraryLocalLoadResult {
    LibraryLocalLoadResult(
        content: LibraryLoadedContent(
            canvasGroups: buildCanvasLibraryGroups(canvases: canvases, regionLabelsByID: regionLabelsByID),
            cloudOnlyPlanRows: cloudOnlyPlanRows,
            recordingGroups: buildRecordingLibraryGroups(recordings: recordings, regionLabelsByID: regionLabelsByID, activitySyncStates: activitySyncStates)
        ),
        regionLabelsByID: regionLabelsByID
    )
}

func reconcileLibraryContent(
    userID: String,
    regionLabelsByID: [String: String],
    regionCandidates: [MapRegionBoundsCandidate],
    reconciler: any LibraryCanvasReconciling
) async throws -> LibraryReconcileUpdate {
    let reconcileResult = try await reconciler.reconcileLibraryCanvases(
        userID: userID,
        regionCandidates: regionCandidates
    )
    return LibraryReconcileUpdate(
        canvasGroups: buildCanvasLibraryGroups(canvases: reconcileResult.canvases, regionLabelsByID: regionLabelsByID),
        cloudOnlyPlanRows: buildCloudOnlyPlanRows(
            cacheEntries: try reconciler.cloudOnlyPlans(userID: userID),
            localCanvases: reconcileResult.canvases,
            regionLabelsByID: regionLabelsByID
        ),
        reconcileResult: reconcileResult
    )
}
