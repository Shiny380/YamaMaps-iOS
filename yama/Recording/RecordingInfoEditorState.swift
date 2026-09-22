import Foundation

struct DisplayedSavedRecording: Equatable, Sendable {
    let recording: SavedRouteRecording
    let payload: RouteDisplayPayload
    let recordedDurationMilliseconds: Int64?
    let stats: RecordedRouteStats
    let points: [RecordedTrackPoint]
    let isTransient: Bool
    let cloudOnlyActivitySource: CloudOnlyActivitySource?

    init(
        recording: SavedRouteRecording,
        payload: RouteDisplayPayload,
        recordedDurationMilliseconds: Int64?,
        stats: RecordedRouteStats,
        points: [RecordedTrackPoint],
        isTransient: Bool = false,
        cloudOnlyActivitySource: CloudOnlyActivitySource? = nil
    ) {
        self.recording = recording
        self.payload = payload
        self.recordedDurationMilliseconds = recordedDurationMilliseconds
        self.stats = stats
        self.points = points
        self.isTransient = isTransient
        self.cloudOnlyActivitySource = cloudOnlyActivitySource
    }

    var elevationProfile: ElevationProfile? {
        deriveRecordedRouteElevationProfile(points)
    }
}

struct RecordingInfoEditorSession: Equatable, Sendable, Identifiable {
    let savedRecording: SavedRouteRecording

    var id: String {
        savedRecording.id
    }
}

enum RecordingInfoStatsState: Equatable, Sendable {
    case unloaded
    case loading
    case loaded(recordedDurationMilliseconds: Int64?, stats: RecordedRouteStats, elevationProfile: ElevationProfile?)
    case failed
}

func canConfirmRecordingInfo(
    editor: RecordingInfoEditorSession?,
    title: String
) -> Bool {
    editor != nil && !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

func hasRecordingInfoChanges(
    editor: RecordingInfoEditorSession?,
    title: String,
    notes: String
) -> Bool {
    guard let editor else {
        return false
    }
    return editor.savedRecording.name != title.trimmingCharacters(in: .whitespacesAndNewlines) ||
        normalizeRecordingNotes(editor.savedRecording.notes) != normalizeRecordingNotes(notes)
}

func recordingInfoConfirmLabel(
    editor: RecordingInfoEditorSession?,
    title: String,
    notes: String
) -> String {
    guard let editor else {
        return "Close"
    }
    return hasRecordingInfoChanges(editor: editor, title: title, notes: notes) ? "Apply" : "Close"
}

func loadedRecordingInfoStatsFromDisplayedRoute(
    savedRecordingID: String,
    displayedSavedRoute: DisplayedSavedRecording?
) -> RecordingInfoStatsState? {
    guard displayedSavedRoute?.recording.id == savedRecordingID,
          let displayedSavedRoute else {
        return nil
    }
    return .loaded(
        recordedDurationMilliseconds: displayedSavedRoute.recordedDurationMilliseconds,
        stats: displayedSavedRoute.stats,
        elevationProfile: displayedSavedRoute.elevationProfile
    )
}

func loadedRecordingInfoStatsFromRoute(_ route: RecordedRoute) -> RecordingInfoStatsState {
    .loaded(
        recordedDurationMilliseconds: route.recordedDurationMilliseconds,
        stats: calculateRecordedRouteStats(route),
        elevationProfile: deriveRecordedRouteElevationProfile(route.points)
    )
}

func loadRecordingInfoStatsFromRepository(
    savedRecording: SavedRouteRecording,
    repository: RecordingGPXRepository
) -> RecordingInfoStatsState {
    repository.loadSavedRoute(savedRecording).map(loadedRecordingInfoStatsFromRoute) ?? .failed
}

func openSavedRecordingInfoEditor(
    savedRecording: SavedRouteRecording,
    displayedSavedRoute: DisplayedSavedRecording?
) -> (editor: RecordingInfoEditorSession, title: String, notes: String, statsState: RecordingInfoStatsState) {
    (
        editor: RecordingInfoEditorSession(savedRecording: savedRecording),
        title: savedRecording.name,
        notes: savedRecording.notes,
        statsState: loadedRecordingInfoStatsFromDisplayedRoute(
            savedRecordingID: savedRecording.id,
            displayedSavedRoute: displayedSavedRoute
        ) ?? .unloaded
    )
}

func applyUpdatedRecordingInfoToDisplayedSavedRecording(
    displayedSavedRoute: DisplayedSavedRecording?,
    originalRecordingID: String,
    updatedRecording: SavedRouteRecording
) -> DisplayedSavedRecording? {
    guard let displayedSavedRoute,
          displayedSavedRoute.recording.id == originalRecordingID else {
        return displayedSavedRoute
    }

    let updatedPayload = RouteDisplayPayload(
        recordingID: updatedRecording.id,
        regionID: updatedRecording.regionMetadata.regionID,
        name: updatedRecording.name,
        pointCount: displayedSavedRoute.payload.pointCount,
        startTrackingAfterDisplay: displayedSavedRoute.payload.startTrackingAfterDisplay
    )
    return DisplayedSavedRecording(
        recording: updatedRecording,
        payload: updatedPayload,
        recordedDurationMilliseconds: displayedSavedRoute.recordedDurationMilliseconds,
        stats: displayedSavedRoute.stats,
        points: displayedSavedRoute.points
    )
}

private func normalizeRecordingNotes(_ value: String) -> String {
    let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? "" : trimmed
}
