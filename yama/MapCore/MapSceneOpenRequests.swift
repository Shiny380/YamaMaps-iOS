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

enum PendingLibraryMapOpenRequest: Equatable, Sendable, Codable {
    case canvas(LibraryCanvasOpenPayload)
    case recording(LibraryRecordingOpenPayload)
}

struct ImportedGeoJSONOpenPayload: Equatable, Sendable, Codable {
    let regionID: String
    let canvasID: String
    let canvasName: String
}

enum PendingExternalMapOpenRequest: Equatable, Sendable, Codable {
    case geoJSON(ImportedGeoJSONOpenPayload)
    case gpx(RouteDisplayPayload)
}

enum ResolvedMapSceneOpenAction: Equatable, Sendable, Codable {
    case openCanvas(LibraryCanvasOpenPayload)
    case openRecording(LibraryRecordingOpenPayload)
    case openImportedGeoJSON(ImportedGeoJSONOpenPayload)
    case openImportedGPX(RouteDisplayPayload)
}

func resolveMapSceneOpenAction(
    libraryRequest: PendingLibraryMapOpenRequest?,
    externalRequest: PendingExternalMapOpenRequest?,
    selectedTarget: SelectedMapTarget?
) -> ResolvedMapSceneOpenAction? {
    let activeRegionID = selectedTarget?.canonicalRegionID

    if let libraryRequest {
        switch libraryRequest {
        case let .canvas(payload) where activeRegionID == payload.regionID:
            return .openCanvas(payload)
        case let .recording(payload) where activeRegionID == payload.route.regionID:
            return .openRecording(payload)
        default:
            break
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
