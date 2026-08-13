import Foundation

struct RouteDisplayPayload: Equatable, Sendable, Codable {
    let recordingID: String
    let regionID: String?
    let name: String
    let pointCount: Int
    let startTrackingAfterDisplay: Bool

    init(
        recordingID: String,
        regionID: String?,
        name: String,
        pointCount: Int,
        startTrackingAfterDisplay: Bool = false
    ) {
        self.recordingID = recordingID.trimmingCharacters(in: .whitespacesAndNewlines)
        self.regionID = regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.pointCount = pointCount
        self.startTrackingAfterDisplay = startTrackingAfterDisplay
    }
}

enum PendingRouteDisplayRequest: Equatable, Sendable, Codable {
    case awaitRecordingRegion(payload: RouteDisplayPayload, targetRegionID: String)
    case awaitOfflineRegion(payload: RouteDisplayPayload, originOfflineRegionID: String?, targetOfflineRegionID: String)
}

struct MapRouteDisplayState: Equatable, Sendable, Codable {
    let displayedRoute: RouteDisplayPayload?
    let pendingRequest: PendingRouteDisplayRequest?

    init(
        displayedRoute: RouteDisplayPayload? = nil,
        pendingRequest: PendingRouteDisplayRequest? = nil
    ) {
        self.displayedRoute = displayedRoute
        self.pendingRequest = pendingRequest
    }
}

func canDisplayPendingRoute(
    _ request: PendingRouteDisplayRequest,
    selectedTarget: SelectedMapTarget?
) -> Bool {
    switch request {
    case let .awaitRecordingRegion(_, targetRegionID):
        return selectedTarget?.canonicalRegionID == targetRegionID
    case let .awaitOfflineRegion(_, _, targetOfflineRegionID):
        return selectedTarget?.offlineTarget?.offlineRegionID == targetOfflineRegionID
    }
}

func resolveDisplayedRoute(
    from request: PendingRouteDisplayRequest,
    selectedTarget: SelectedMapTarget?
) -> RouteDisplayPayload? {
    guard canDisplayPendingRoute(request, selectedTarget: selectedTarget) else {
        return nil
    }

    switch request {
    case let .awaitRecordingRegion(payload, _),
         let .awaitOfflineRegion(payload, _, _):
        return payload
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
