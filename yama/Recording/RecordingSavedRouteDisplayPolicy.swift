import Foundation

struct OfflineSavedRouteCandidate: Equatable, Sendable {
    let offlineRegionID: String
    let bounds: RegionBounds
    let sourceRegionID: String?
}

struct SavedRouteDisplaySelectionState: Equatable, Sendable {
    let mapMode: MapSceneMode
    let currentOfflineRegionID: String?
    let currentOfflineRegionBounds: RegionBounds?
    let currentOfflineSourceRegionID: String?
    let offlineRouteCandidates: [OfflineSavedRouteCandidate]

    init(
        mapMode: MapSceneMode,
        currentOfflineRegionID: String? = nil,
        currentOfflineRegionBounds: RegionBounds? = nil,
        currentOfflineSourceRegionID: String? = nil,
        offlineRouteCandidates: [OfflineSavedRouteCandidate] = []
    ) {
        self.mapMode = mapMode
        self.currentOfflineRegionID = currentOfflineRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.currentOfflineRegionBounds = currentOfflineRegionBounds
        self.currentOfflineSourceRegionID = currentOfflineSourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.offlineRouteCandidates = offlineRouteCandidates
    }
}

enum SavedRouteDisplayDecision: Equatable, Sendable {
    case showNow(RouteDisplayPayload)
    case `defer`(PendingRouteDisplayRequest)
    case showError(String)
}

struct ResolvedOfflineSavedRouteOpen: Equatable, Sendable {
    let openInCurrentRegion: Bool
    let targetOfflineRegionID: String?
}

func resolveSavedRecordingDisplayDecision(
    savedRecording: SavedRouteRecording,
    loadedRoute: RecordedRoute?,
    loadedPoints: [RecordedTrackPoint],
    state: SavedRouteDisplaySelectionState,
    startTrackingAfterDisplay: Bool
) -> SavedRouteDisplayDecision {
    let payload = RouteDisplayPayload(
        recordingID: savedRecording.id,
        regionID: savedRecording.regionMetadata.regionID,
        name: loadedRoute?.name ?? savedRecording.name,
        pointCount: loadedPoints.count,
        startTrackingAfterDisplay: startTrackingAfterDisplay
    )

    if state.mapMode == .offline {
        let resolvedOfflineOpen = resolveOfflineSavedRouteOpen(
            routePoints: loadedPoints,
            currentOfflineRegionID: state.currentOfflineRegionID,
            currentOfflineRegionBounds: state.currentOfflineRegionBounds,
            currentSourceRegionID: state.currentOfflineSourceRegionID,
            offlineRegions: state.offlineRouteCandidates
        )
        let fallbackRegionID: String?
        if resolvedOfflineOpen?.openInCurrentRegion == false {
            fallbackRegionID = resolvedOfflineOpen?.targetOfflineRegionID
        } else {
            fallbackRegionID = nil
        }
        if let fallbackRegionID {
            return .defer(
                .awaitOfflineRegion(
                    payload: payload,
                    originOfflineRegionID: state.currentOfflineRegionID,
                    targetOfflineRegionID: fallbackRegionID
                )
            )
        }
        if resolvedOfflineOpen?.openInCurrentRegion != true {
            return .showError("No offline region for route")
        }
    }

    return .showNow(payload)
}

func resolveOfflineSavedRouteOpen(
    routePoints: [RecordedTrackPoint],
    currentOfflineRegionID: String?,
    currentOfflineRegionBounds: RegionBounds?,
    currentSourceRegionID: String?,
    offlineRegions: [OfflineSavedRouteCandidate]
) -> ResolvedOfflineSavedRouteOpen? {
    if !routeMatchesBounds(routePoints: routePoints, bounds: currentOfflineRegionBounds) {
        guard let canonicalSourceRegionID = currentSourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty else {
            return nil
        }
        guard let fallbackRegion = offlineRegions.first(where: { region in
            region.offlineRegionID != currentOfflineRegionID &&
            region.sourceRegionID == canonicalSourceRegionID &&
            routeMatchesBounds(routePoints: routePoints, bounds: region.bounds)
        }) else {
            return nil
        }
        return ResolvedOfflineSavedRouteOpen(
            openInCurrentRegion: false,
            targetOfflineRegionID: fallbackRegion.offlineRegionID
        )
    }

    return ResolvedOfflineSavedRouteOpen(
        openInCurrentRegion: true,
        targetOfflineRegionID: currentOfflineRegionID
    )
}

func applyUpdatedRecordingInfoToDisplayedRoute(
    displayedRoute: RouteDisplayPayload?,
    originalRecordingID: String,
    updatedRecording: SavedRouteRecording
) -> RouteDisplayPayload? {
    guard displayedRoute?.recordingID == originalRecordingID else {
        return displayedRoute
    }
    return RouteDisplayPayload(
        recordingID: updatedRecording.id,
        regionID: updatedRecording.regionMetadata.regionID,
        name: updatedRecording.name,
        pointCount: displayedRoute?.pointCount ?? 0,
        startTrackingAfterDisplay: displayedRoute?.startTrackingAfterDisplay ?? false
    )
}

private func routeMatchesBounds(
    routePoints: [RecordedTrackPoint],
    bounds: RegionBounds?
) -> Bool {
    guard let bounds,
          let routeStart = routePoints.first,
          let routeEnd = routePoints.last else {
        return false
    }
    return bounds.contains(latitude: routeStart.latitude, longitude: routeStart.longitude) &&
        bounds.contains(latitude: routeEnd.latitude, longitude: routeEnd.longitude)
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
