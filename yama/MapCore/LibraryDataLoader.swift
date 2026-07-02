import Foundation

func loadLibraryContent(
    userID: String,
    availableRegionsRoot: NavRegion?,
    offlineRegions: [OfflineRegionListItem]
) throws -> LibraryLoadedContent {
    let regionLabelsByID = buildLibraryRegionLabels(
        availableRegionsRoot: availableRegionsRoot,
        offlineSources: buildLibraryOfflineRegionSources(offlineRegions: offlineRegions)
    )
    let canvasRepository = CanvasRepository()
    let recordingRepository = RecordingGPXRepository()
    let canvases = try canvasRepository.loadAllCanvases(userID: userID)
    let recordings = recordingRepository.listAllSavedRecordings(forUserID: userID)
    return LibraryLoadedContent(
        canvasGroups: buildCanvasLibraryGroups(canvases: canvases, regionLabelsByID: regionLabelsByID),
        recordingGroups: buildRecordingLibraryGroups(recordings: recordings, regionLabelsByID: regionLabelsByID)
    )
}
