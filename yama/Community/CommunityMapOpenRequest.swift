import Foundation

struct PendingCommunityMapOpenRequest: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let title: String
    let notes: String
    let drawings: [MapDrawing]
    var author: GeoJSONPublishedAuthor? = nil
}

struct PendingCommunityMapOpenAction: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let title: String
    let notes: String
    let drawings: [MapDrawing]
    var author: GeoJSONPublishedAuthor? = nil
}

struct CommunityCanvasOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let title: String
    let notes: String
    let drawings: [MapDrawing]
    var author: GeoJSONPublishedAuthor? = nil
}

func shouldAutoOpenCommunityPlanInfo(
    notes: String,
    authorUserID: String?,
    currentUserID: String?
) -> Bool {
    guard !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let currentUserID = currentUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
          !currentUserID.isEmpty else {
        return false
    }

    guard let authorUserID = authorUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
          !authorUserID.isEmpty else {
        return true
    }
    return authorUserID != currentUserID
}

func resolvePendingCommunityMapOpenAction(
    request: PendingCommunityMapOpenRequest?,
    activeCanvasRegionID: String?
) -> PendingCommunityMapOpenAction? {
    guard let request,
          activeCanvasRegionID == request.regionID else {
        return nil
    }

    return PendingCommunityMapOpenAction(
        requestToken: request.requestToken,
        regionID: request.regionID,
        title: request.title,
        notes: request.notes,
        drawings: request.drawings,
        author: request.author
    )
}

func resolveCommunityCanvasResolvedMapOpenAction(
    _ action: ResolvedMapSceneOpenAction?
) -> CommunityCanvasOpenPayload? {
    guard case let .openCommunityCanvas(payload) = action else {
        return nil
    }
    return payload
}

@MainActor
func loadPublishedCanvasIntoSession(
    regionID: String,
    title: String,
    notes: String,
    drawings: [MapDrawing],
    author: GeoJSONPublishedAuthor? = nil,
    drawingCanvasSession: DrawingCanvasSessionState
) {
    let info = CanvasInfo(title: title, notes: notes)
    let baseline = CanvasDraftBaseline.fromPublishedCanvas(info: info, drawings: drawings)

    drawingCanvasSession.loadedCanvasRegionID = regionID
    drawingCanvasSession.canvasState.loadCanvas(savedDrawings: drawings)
    drawingCanvasSession.currentCanvasSourceID = nil
    drawingCanvasSession.currentCloudOnlyPlanSource = nil
    drawingCanvasSession.currentCommunityPublishedAuthor = author
    drawingCanvasSession.currentCanvasInfo = info.isEmpty ? nil : info
    drawingCanvasSession.currentCanvasBaseline = baseline
    drawingCanvasSession.setDraft(
        CanvasDraft(
            sourceCanvasID: nil,
            communityPublishedAuthor: author,
            info: info,
            drawings: drawings,
            baseline: baseline
        ),
        forRegionID: regionID
    )
}
