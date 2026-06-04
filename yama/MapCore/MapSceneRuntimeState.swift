import Foundation

enum MapSceneMode: String, Equatable, Sendable, Codable {
    case online
    case offline
}

struct ResolvedStyleSelection: Equatable, Sendable, Codable {
    let styleID: String?
    let styleURI: String
}

struct OfflineRegionMetadata: Equatable, Sendable, Codable {
    let regionID: String?
    let sourceRegionID: String?
    let sourceRegionName: String?
    let userLabel: String?
    let styleID: String?
    let selectedSourceIDs: [String]
    let bounds: RegionBounds?

    init(
        regionID: String? = nil,
        sourceRegionID: String? = nil,
        sourceRegionName: String? = nil,
        userLabel: String? = nil,
        styleID: String? = nil,
        selectedSourceIDs: [String] = [],
        bounds: RegionBounds? = nil
    ) {
        self.regionID = regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionID = sourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionName = sourceRegionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.userLabel = userLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.styleID = styleID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.selectedSourceIDs = selectedSourceIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        self.bounds = bounds
    }
}

struct StyleLayer: Equatable, Sendable, Codable {
    let id: String

    init(id: String) {
        self.id = id
    }
}

enum SourceLegend: Equatable, Sendable, Codable {
    case colorScale(ColorScaleLegend)
    case colorWheel(ColorWheelLegend)
}

struct ColorScaleLegend: Equatable, Sendable, Codable {
    let title: String
    let unit: String?
    let items: [LegendItem]
}

struct ColorWheelLegend: Equatable, Sendable, Codable {
    let title: String
    let unit: String?
    let items: [LegendItem]
}

struct LegendItem: Equatable, Sendable, Codable {
    let label: String
    let color: String
}

struct TileSource: Equatable, Sendable, Codable {
    let id: String
    let label: String
    let type: String?
    let isRaster: Bool
    let layers: [StyleLayer]
    let legend: SourceLegend?
    let provider: String?

    init(
        id: String,
        label: String,
        type: String? = nil,
        isRaster: Bool = false,
        layers: [StyleLayer],
        legend: SourceLegend? = nil,
        provider: String? = nil
    ) {
        self.id = id
        self.label = label
        self.type = type?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.isRaster = isRaster
        self.layers = layers
        self.legend = legend
        self.provider = provider?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
    }
}

struct LayerGroup: Equatable, Sendable, Codable {
    let id: String
    let label: String
    let isRaster: Bool
    let layers: [StyleLayer]
    let visible: Bool
    let opacity: Double
    let avoidOverlap: Bool

    init(
        id: String,
        label: String,
        isRaster: Bool = false,
        layers: [StyleLayer],
        visible: Bool = true,
        opacity: Double = 0.6,
        avoidOverlap: Bool = false
    ) {
        self.id = id
        self.label = label
        self.isRaster = isRaster
        self.layers = layers
        self.visible = visible
        self.opacity = opacity
        self.avoidOverlap = avoidOverlap
    }
}

struct StyleStateBucket: Equatable, Sendable, Codable {
    let selectedStyleID: String?
    let requestedStyleURI: String?
    let loadedStyleURI: String?
    let loadedStyleJSON: String?
    let tileSettings: [String: TileSource]
    let layerGroups: [String: LayerGroup]

    init(
        selectedStyleID: String? = nil,
        requestedStyleURI: String? = nil,
        loadedStyleURI: String? = nil,
        loadedStyleJSON: String? = nil,
        tileSettings: [String: TileSource] = [:],
        layerGroups: [String: LayerGroup] = [:]
    ) {
        self.selectedStyleID = selectedStyleID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.requestedStyleURI = requestedStyleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.loadedStyleURI = loadedStyleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.loadedStyleJSON = loadedStyleJSON?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.tileSettings = tileSettings
        self.layerGroups = layerGroups
    }

    func withRequestedStyle(_ selection: ResolvedStyleSelection) -> StyleStateBucket {
        if requestedStyleURI == selection.styleURI {
            return StyleStateBucket(
                selectedStyleID: selection.styleID,
                requestedStyleURI: requestedStyleURI,
                loadedStyleURI: loadedStyleURI,
                loadedStyleJSON: loadedStyleJSON,
                tileSettings: tileSettings,
                layerGroups: layerGroups
            )
        }

        return StyleStateBucket(
            selectedStyleID: selection.styleID,
            requestedStyleURI: selection.styleURI
        )
    }

    func clearingRequestedStyle() -> StyleStateBucket {
        StyleStateBucket(selectedStyleID: selectedStyleID)
    }

    func withLoadedStyle(
        styleURI: String,
        styleJSON: String?,
        styleID: String?,
        parsedTileSettings: [String: TileSource],
        parsedLayerGroups: [String: LayerGroup]
    ) -> StyleStateBucket {
        StyleStateBucket(
            selectedStyleID: styleID,
            requestedStyleURI: requestedStyleURI,
            loadedStyleURI: styleURI,
            loadedStyleJSON: styleJSON,
            tileSettings: parsedTileSettings,
            layerGroups: parsedLayerGroups
        )
    }

    func withLayerGroups(_ layerGroups: [String: LayerGroup]) -> StyleStateBucket {
        StyleStateBucket(
            selectedStyleID: selectedStyleID,
            requestedStyleURI: requestedStyleURI,
            loadedStyleURI: loadedStyleURI,
            loadedStyleJSON: loadedStyleJSON,
            tileSettings: tileSettings,
            layerGroups: layerGroups
        )
    }
}

final class MapSceneNativeMapReferences {
    weak var mapView: AnyObject?
    weak var mapController: AnyObject?

    init(mapView: AnyObject? = nil, mapController: AnyObject? = nil) {
        self.mapView = mapView
        self.mapController = mapController
    }
}

final class MapSceneCameraReferences {
    var savedCamera: SavedMapCamera?
    var observedCamera: SavedMapCamera?
    var bearingBoxCamera: SavedMapCamera?

    init(
        savedCamera: SavedMapCamera? = nil,
        observedCamera: SavedMapCamera? = nil,
        bearingBoxCamera: SavedMapCamera? = nil
    ) {
        self.savedCamera = savedCamera
        self.observedCamera = observedCamera
        self.bearingBoxCamera = bearingBoxCamera
    }
}

struct MapSceneRuntimeState {
    let selectedTarget: SelectedMapTarget?
    let offlineMetadata: OfflineRegionMetadata?
    let onlineStyleBucket: StyleStateBucket
    let offlineStyleBucket: StyleStateBucket
    let routeDisplay: MapRouteDisplayState
    let mapReferences: MapSceneNativeMapReferences
    let cameraReferences: MapSceneCameraReferences

    init(
        selectedTarget: SelectedMapTarget?,
        offlineMetadata: OfflineRegionMetadata? = nil,
        onlineStyleBucket: StyleStateBucket = StyleStateBucket(),
        offlineStyleBucket: StyleStateBucket = StyleStateBucket(),
        routeDisplay: MapRouteDisplayState = MapRouteDisplayState(),
        mapReferences: MapSceneNativeMapReferences = MapSceneNativeMapReferences(),
        cameraReferences: MapSceneCameraReferences = MapSceneCameraReferences()
    ) {
        self.selectedTarget = selectedTarget
        self.offlineMetadata = offlineMetadata
        self.onlineStyleBucket = onlineStyleBucket
        self.offlineStyleBucket = offlineStyleBucket
        self.routeDisplay = routeDisplay
        self.mapReferences = mapReferences
        self.cameraReferences = cameraReferences
    }

    var mode: MapSceneMode {
        switch selectedTarget {
        case .offline:
            .offline
        case .online, .none:
            .online
        }
    }

    var activeStyleBucket: StyleStateBucket {
        switch mode {
        case .online:
            onlineStyleBucket
        case .offline:
            offlineStyleBucket
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
