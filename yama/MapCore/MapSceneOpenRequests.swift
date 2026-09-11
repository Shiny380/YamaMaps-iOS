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

struct CloudActivityMapOpenPayload: Equatable, Sendable, Codable {
    let requestToken: Int
    let activityID: String
    let regionID: String
    let route: RecordedRoute
}

struct PendingCloudActivityMapOpenRequest: Equatable, Sendable, Codable {
    let requestToken: Int
    let activityID: String
    let regionID: String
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
    case openCloudActivity(CloudActivityMapOpenPayload)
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
