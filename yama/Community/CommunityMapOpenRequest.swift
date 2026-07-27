import Foundation

struct PendingCommunityMapOpenRequest: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let title: String
    let notes: String
    let drawings: [MapDrawing]
}

struct PendingCommunityMapOpenAction: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let title: String
    let notes: String
    let drawings: [MapDrawing]
}

struct CommunityCanvasOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let title: String
    let notes: String
    let drawings: [MapDrawing]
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
        drawings: request.drawings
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

func applyPublishedCanvasOpenPresentation(
    setDrawingCanvasVisible: (Bool) -> Void,
    setActivityState: (MapActivityState) -> Void
) {
    setDrawingCanvasVisible(true)
    setActivityState(.default)
}

@MainActor
func loadPublishedCanvasIntoSession(
    regionID: String,
    title: String,
    notes: String,
    drawings: [MapDrawing],
    drawingCanvasSession: DrawingCanvasSessionState
) {
    let info = CanvasInfo(title: title, notes: notes)
    let baseline = CanvasDraftBaseline.fromPublishedCanvas(info: info, drawings: drawings)

    drawingCanvasSession.loadedCanvasRegionID = regionID
    drawingCanvasSession.canvasState.loadCanvas(savedDrawings: drawings)
    drawingCanvasSession.currentCanvasSourceID = nil
    drawingCanvasSession.currentCanvasInfo = info.isEmpty ? nil : info
    drawingCanvasSession.currentCanvasBaseline = baseline
    drawingCanvasSession.setDraft(
        CanvasDraft(
            sourceCanvasID: nil,
            info: info,
            drawings: drawings,
            baseline: baseline
        ),
        forRegionID: regionID
    )
}
