import Foundation

struct LibraryCanvasOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let canvasID: String
    let canvasName: String
}

struct LibraryRecordingOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let route: RouteDisplayPayload
}

enum LibraryMapOpenTarget: Equatable, Sendable, Codable {
    case canvas(LibraryCanvasOpenPayload)
    case recording(LibraryRecordingOpenPayload)
}

struct PendingLibraryMapOpenRequest: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let target: LibraryMapOpenTarget

    static func canvas(_ payload: LibraryCanvasOpenPayload) -> PendingLibraryMapOpenRequest {
        PendingLibraryMapOpenRequest(
            requestToken: payload.requestToken,
            regionID: payload.regionID,
            target: .canvas(payload)
        )
    }

    static func recording(_ payload: LibraryRecordingOpenPayload) -> PendingLibraryMapOpenRequest {
        PendingLibraryMapOpenRequest(
            requestToken: payload.requestToken,
            regionID: payload.route.regionID ?? "",
            target: .recording(payload)
        )
    }
}

struct ImportedGeoJSONOpenPayload: Equatable, Sendable, Codable {
    let regionID: String
    let canvasID: String
    let canvasName: String
}

struct CloudOnlyPlanMapOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let summary: GeoJSONPrivateDocumentListItem
    let title: String
    let notes: String
    let drawings: [MapDrawing]
}

struct PendingCloudOnlyPlanMapOpenRequest: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let summary: GeoJSONPrivateDocumentListItem
    let title: String
    let notes: String
    let drawings: [MapDrawing]
}

struct CloudOnlyActivitySource: Equatable, Sendable, Codable {
    let activity: ActivityCloudSummary
    let gpx: Data
    let fallbackRegionMetadata: RecordingRegionMetadata?

    var cloudOnlyRow: CloudOnlyActivityRow {
        CloudOnlyActivityRow(
            activity: activity,
            inferredRegionID: fallbackRegionMetadata?.regionID,
            regionDisplayLabel: fallbackRegionMetadata?.regionName
        )
    }
}

struct CloudActivityMapOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let source: CloudOnlyActivitySource
    let route: RecordedRoute
}

struct PendingCloudActivityMapOpenRequest: Equatable, Sendable, Codable {
    let requestToken: Int
    let regionID: String
    let source: CloudOnlyActivitySource
    let route: RecordedRoute
}

enum PendingExternalMapOpenRequest: Equatable, Sendable, Codable {
    case geoJSON(ImportedGeoJSONOpenPayload)
    case gpx(RouteDisplayPayload)
}

enum PendingLibraryMapOpenAction: Equatable, Sendable, Codable {
    case openCanvas(LibraryCanvasOpenPayload)
    case openRecording(LibraryRecordingOpenPayload)
}

enum ResolvedMapSceneOpenAction: Equatable, Sendable, Codable {
    case openCanvas(LibraryCanvasOpenPayload)
    case openRecording(LibraryRecordingOpenPayload)
    case openImportedGeoJSON(ImportedGeoJSONOpenPayload)
    case openImportedGPX(RouteDisplayPayload)
    case openCommunityCanvas(CommunityCanvasOpenPayload)
    case openCloudOnlyPlan(CloudOnlyPlanMapOpenPayload)
    case openCloudActivity(CloudActivityMapOpenPayload)
}

@MainActor
func loadCloudOnlyPlanIntoSession(
    payload: CloudOnlyPlanMapOpenPayload,
    drawingCanvasSession: DrawingCanvasSessionState
) {
    let info = CanvasInfo(title: payload.title, notes: payload.notes)
    let source = CloudOnlyPlanSource(summary: payload.summary)
    let baseline = CanvasDraftBaseline.fromPublishedCanvas(info: info, drawings: payload.drawings)

    drawingCanvasSession.loadedCanvasRegionID = payload.regionID
    drawingCanvasSession.canvasState.loadCanvas(savedDrawings: payload.drawings)
    drawingCanvasSession.currentCanvasSourceID = nil
    drawingCanvasSession.currentCloudOnlyPlanSource = source
    drawingCanvasSession.currentCanvasInfo = info.isEmpty ? nil : info
    drawingCanvasSession.currentCanvasBaseline = baseline
    drawingCanvasSession.setDraft(
        CanvasDraft(
            sourceCanvasID: nil,
            cloudOnlyPlanSource: source,
            info: info,
            drawings: payload.drawings,
            baseline: baseline
        ),
        forRegionID: payload.regionID
    )
}

func resolvePendingLibraryMapOpenAction(
    request: PendingLibraryMapOpenRequest?,
    activeCanvasRegionID: String?,
    activeRecordingRegionID: String?
) -> PendingLibraryMapOpenAction? {
    guard let request else {
        return nil
    }

    switch request.target {
    case let .canvas(payload):
        guard activeCanvasRegionID == request.regionID else {
            return nil
        }
        return .openCanvas(payload)
    case let .recording(payload):
        guard activeRecordingRegionID == request.regionID else {
            return nil
        }
        return .openRecording(payload)
    }
}

func resolveMapSceneOpenAction(
    libraryRequest: PendingLibraryMapOpenRequest?,
    externalRequest: PendingExternalMapOpenRequest?,
    selectedTarget: SelectedMapTarget?
) -> ResolvedMapSceneOpenAction? {
    let activeRegionID = selectedTarget?.canonicalRegionID

    if let libraryAction = resolvePendingLibraryMapOpenAction(
        request: libraryRequest,
        activeCanvasRegionID: activeRegionID,
        activeRecordingRegionID: activeRegionID
    ) {
        switch libraryAction {
        case let .openCanvas(payload):
            return .openCanvas(payload)
        case let .openRecording(payload):
            return .openRecording(payload)
        }
    }

    if let externalRequest {
        switch externalRequest {
        case let .geoJSON(payload) where activeRegionID == payload.regionID:
            return .openImportedGeoJSON(payload)
        case let .gpx(payload) where activeRegionID == payload.regionID:
            return .openImportedGPX(payload)
        default:
            break
        }
    }

    return nil
}
