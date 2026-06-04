import Foundation

struct MapSceneContainerState: Equatable, Sendable {
    let modeLabel: String
    let activityLabel: String
    let selectedTargetSummary: String
    let regionLabel: String?
    let routeLabel: String?
    let runtimeChildrenLabels: [String]
    let showsConnectionBanner: Bool
    let showsEmptySelectionState: Bool
    let showsVisibleLegend: Bool
    let showsMapboxLogo: Bool
    let pendingLibraryLabel: String?
    let pendingFileLabel: String?
    let resolvedOpenLabel: String?

    init(
        input: MapSceneInput,
        selectedOnlineRegionName: String?
    ) {
        self.modeLabel = {
            switch input.selectedTarget {
            case .offline:
                return "Offline"
            case .online, .none:
                return "Online"
            }
        }()
        self.activityLabel = {
            switch input.uiState.activityState {
            case .default:
                return "Default"
            case .createRegion:
                return "Create region"
            case .draw:
                return "Draw"
            case .record:
                return "Record"
            }
        }()
        self.selectedTargetSummary = {
            switch input.selectedTarget {
            case let .online(target):
                return "Online · \(target.regionID)"
            case let .offline(target):
                return "Offline · \(target.offlineRegionID)"
            case nil:
                return "None"
            }
        }()
        self.regionLabel = selectedOnlineRegionName
            ?? input.offlineRegionOpenEffect?.activeRegionName
            ?? input.onlineRegionOpenEffect?.activeRegionName
        self.routeLabel = input.routeDisplay.displayedRoute?.name
        let visibleLegends = resolveVisibleSourceLegends(tileSources: input.tileSources, layerGroups: input.layerGroups)
        self.showsVisibleLegend = !visibleLegends.isEmpty
        self.showsMapboxLogo = shouldShowMapboxLogo(tileSources: input.tileSources, layerGroups: input.layerGroups)
        self.runtimeChildrenLabels = resolveMapSceneRuntimeChildren(input: input).map(\.label)
        self.showsConnectionBanner = input.hasServerConnectionIssue && {
            if case .online = input.selectedTarget {
                return true
            }
            return false
        }()
        self.showsEmptySelectionState = input.selectedTarget == nil
        self.pendingLibraryLabel = {
            switch input.pendingLibraryOpenRequest {
            case let .canvas(payload):
                return "Canvas · \(payload.canvasName)"
            case let .recording(payload):
                return "Recording · \(payload.route.name)"
            case nil:
                return nil
            }
        }()
        self.pendingFileLabel = {
            switch input.pendingExternalOpenRequest {
            case let .geoJSON(payload):
                return "GeoJSON · \(payload.canvasName)"
            case let .gpx(payload):
                return "GPX · \(payload.name)"
            case nil:
                return nil
            }
        }()
        self.resolvedOpenLabel = {
            switch input.resolvedOpenAction {
            case let .openCanvas(payload):
                return "Canvas · \(payload.canvasName)"
            case let .openRecording(payload):
                return "Recording · \(payload.route.name)"
            case let .openImportedGeoJSON(payload):
                return "GeoJSON · \(payload.canvasName)"
            case let .openImportedGPX(payload):
                return "GPX · \(payload.name)"
            case nil:
                return nil
            }
        }()
    }
}
