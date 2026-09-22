import Foundation

struct OpenSavedRecordingResult: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case showNow(DisplayedSavedRecording)
        case `defer`(PendingRouteDisplayRequest)
        case showError(String)
    }

    let action: Action
}

enum DisplayedSavedRecordingSyncAction: Equatable, Sendable {
    case clear
    case keepCurrent
    case updateCurrent(RouteDisplayPayload)
    case load(RouteDisplayPayload)
}

enum RecordingResolvedMapOpenAction: Equatable, Sendable {
    case open(RouteDisplayPayload)
}

func resolveDisplayedSavedRecordingSyncAction(
    routeDisplay: RouteDisplayPayload?,
    currentDisplayedSavedRecording: DisplayedSavedRecording?
) -> DisplayedSavedRecordingSyncAction {
    guard let routeDisplay else {
        return currentDisplayedSavedRecording == nil ? .keepCurrent : .clear
    }
    guard let currentDisplayedSavedRecording else {
        return .load(routeDisplay)
    }
    if currentDisplayedSavedRecording.payload == routeDisplay {
        return .keepCurrent
    }
    if currentDisplayedSavedRecording.recording.id == routeDisplay.recordingID {
        return .updateCurrent(routeDisplay)
    }
    return .load(routeDisplay)
}

func resolveRecordingResolvedMapOpenAction(
    _ action: ResolvedMapSceneOpenAction?
) -> RecordingResolvedMapOpenAction? {
    switch action {
    case let .openRecording(payload):
        return .open(payload.route)
    case let .openImportedGPX(payload):
        return .open(payload)
    case .openCanvas, .openImportedGeoJSON, .openCommunityCanvas, .openCloudOnlyPlan, .openCloudActivity, nil:
        return nil
    }
}

func updateDisplayedSavedRecording(
    _ displayedSavedRecording: DisplayedSavedRecording,
    payload: RouteDisplayPayload
) -> DisplayedSavedRecording {
    DisplayedSavedRecording(
        recording: displayedSavedRecording.recording,
        payload: payload,
        recordedDurationMilliseconds: displayedSavedRecording.recordedDurationMilliseconds,
        stats: displayedSavedRecording.stats,
        points: displayedSavedRecording.points,
        isTransient: displayedSavedRecording.isTransient
    )
}

func loadDisplayedSavedRecording(
    repository: RecordingGPXRepository,
    userID: String,
    routeDisplay: RouteDisplayPayload,
    regionScopedRecordings: [SavedRouteRecording]
) -> DisplayedSavedRecording? {
    let resolvedRecording = regionScopedRecordings.first(where: { $0.id == routeDisplay.recordingID })
        ?? repository.listAllSavedRecordings(forUserID: userID).first(where: { $0.id == routeDisplay.recordingID })
    guard let resolvedRecording,
          let loadedRoute = repository.loadSavedRoute(resolvedRecording) else {
        return nil
    }

    return DisplayedSavedRecording(
        recording: resolvedRecording,
        payload: RouteDisplayPayload(
            recordingID: routeDisplay.recordingID,
            regionID: routeDisplay.regionID,
            name: routeDisplay.name,
            pointCount: loadedRoute.points.count,
            startTrackingAfterDisplay: routeDisplay.startTrackingAfterDisplay
        ),
        recordedDurationMilliseconds: loadedRoute.recordedDurationMilliseconds,
        stats: calculateRecordedRouteStats(loadedRoute),
        points: loadedRoute.points
    )
}

@MainActor
func openSavedRecordingForDisplay(
    repository: RecordingGPXRepository,
    savedRecording: SavedRouteRecording,
    selectionState: SavedRouteDisplaySelectionState,
    startTrackingAfterDisplay: Bool
) async -> OpenSavedRecordingResult {
    guard let loadedRoute = repository.loadSavedRoute(savedRecording) else {
        return OpenSavedRecordingResult(action: .showError("Couldn't load route"))
    }

    let loadedPoints = loadedRoute.points
    let decision = resolveSavedRecordingDisplayDecision(
        savedRecording: savedRecording,
        loadedRoute: loadedRoute,
        loadedPoints: loadedPoints,
        state: selectionState,
        startTrackingAfterDisplay: startTrackingAfterDisplay
    )

    switch decision {
    case let .showNow(payload):
        return OpenSavedRecordingResult(
            action: .showNow(
                DisplayedSavedRecording(
                    recording: savedRecording,
                    payload: payload,
                    recordedDurationMilliseconds: loadedRoute.recordedDurationMilliseconds,
                    stats: calculateRecordedRouteStats(loadedRoute),
                    points: loadedPoints
                )
            )
        )
    case let .defer(request):
        return OpenSavedRecordingResult(action: .defer(request))
    case let .showError(message):
        return OpenSavedRecordingResult(action: .showError(message))
    }
}

func resolveRecordingSelectionState(
    input: MapSceneInput,
    offlineRegions: [OfflineRegionListItem]
) -> SavedRouteDisplaySelectionState {
    SavedRouteDisplaySelectionState(
        mapMode: input.mode,
        currentOfflineRegionID: input.selectedTarget?.offlineTarget?.offlineRegionID,
        currentOfflineRegionBounds: input.offlineRegionDefinition?.bounds ?? input.offlineRegionOpenEffect?.metadata.bounds,
        currentOfflineSourceRegionID: input.selectedTarget?.offlineTarget?.sourceRegionID,
        offlineRouteCandidates: offlineRegions.map {
            OfflineSavedRouteCandidate(
                offlineRegionID: $0.id,
                bounds: $0.bounds,
                sourceRegionID: $0.sourceRegionID
            )
        }
    )
}

func findRegion(in root: NavRegion?, regionID: String) -> NavRegion? {
    guard let root else {
        return nil
    }
    if root.id == regionID {
        return root
    }
    for child in root.subRegions {
        if let resolved = findRegion(in: child, regionID: regionID) {
            return resolved
        }
    }
    return nil
}
