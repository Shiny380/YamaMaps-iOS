import CoreLocation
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
    let url: String?
    let styleID: String?
    let selectedSourceIDs: [String]
    let isDefaultRegion: Bool
    let isHidden: Bool
    let bounds: RegionBounds?

    init(
        regionID: String? = nil,
        sourceRegionID: String? = nil,
        sourceRegionName: String? = nil,
        userLabel: String? = nil,
        url: String? = nil,
        styleID: String? = nil,
        selectedSourceIDs: [String] = [],
        isDefaultRegion: Bool = false,
        isHidden: Bool = false,
        bounds: RegionBounds? = nil
    ) {
        self.regionID = regionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionID = sourceRegionID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.sourceRegionName = sourceRegionName?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.userLabel = userLabel?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.url = url?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.styleID = styleID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.selectedSourceIDs = selectedSourceIDs
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        self.isDefaultRegion = isDefaultRegion
        self.isHidden = isHidden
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
    let access: EntitlementAccessLevel
    let isRaster: Bool
    let layers: [StyleLayer]
    let visible: Bool
    let opacity: Double
    let avoidOverlap: Bool

    init(
        id: String,
        label: String,
        access: EntitlementAccessLevel = .free,
        isRaster: Bool = false,
        layers: [StyleLayer],
        visible: Bool = true,
        opacity: Double = 0.6,
        avoidOverlap: Bool = false
    ) {
        self.id = id
        self.label = label
        self.access = access
        self.isRaster = isRaster
        self.layers = layers
        self.visible = visible
        self.opacity = opacity
        self.avoidOverlap = avoidOverlap
    }

    func updatingVisibility(_ visible: Bool) -> LayerGroup {
        LayerGroup(
            id: id,
            label: label,
            access: access,
            isRaster: isRaster,
            layers: layers,
            visible: visible,
            opacity: opacity,
            avoidOverlap: avoidOverlap
        )
    }

    func updatingOpacity(_ opacity: Double) -> LayerGroup {
        LayerGroup(
            id: id,
            label: label,
            access: access,
            isRaster: isRaster,
            layers: layers,
            visible: visible,
            opacity: opacity,
            avoidOverlap: avoidOverlap
        )
    }

    func applyingOverride(_ override: LayerGroupOverride) -> LayerGroup {
        LayerGroup(
            id: id,
            label: label,
            access: access,
            isRaster: isRaster,
            layers: layers,
            visible: override.visible ?? visible,
            opacity: override.opacity ?? opacity,
            avoidOverlap: avoidOverlap
        )
    }
}

struct StyleStateBucket: Equatable, Sendable, Codable {
    let selectedStyleID: String?
    let requestedStyleURI: String?
    let loadedStyleURI: String?
    let tileSettings: [String: TileSource]
    let layerGroups: [String: LayerGroup]
    let layerGroupOrder: [String]

    init(
        selectedStyleID: String? = nil,
        requestedStyleURI: String? = nil,
        loadedStyleURI: String? = nil,
        tileSettings: [String: TileSource] = [:],
        layerGroups: [String: LayerGroup] = [:],
        layerGroupOrder: [String] = []
    ) {
        self.selectedStyleID = selectedStyleID?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.requestedStyleURI = requestedStyleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.loadedStyleURI = loadedStyleURI?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.tileSettings = tileSettings
        self.layerGroups = layerGroups
        self.layerGroupOrder = layerGroupOrder
    }

    func withRequestedStyle(_ selection: ResolvedStyleSelection) -> StyleStateBucket {
        if requestedStyleURI == selection.styleURI {
            return StyleStateBucket(
                selectedStyleID: selection.styleID,
                requestedStyleURI: requestedStyleURI,
                loadedStyleURI: loadedStyleURI,
                tileSettings: tileSettings,
                layerGroups: layerGroups,
                layerGroupOrder: layerGroupOrder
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
        styleID: String?,
        parsedTileSettings: [String: TileSource],
        parsedLayerGroups: [String: LayerGroup],
        parsedLayerGroupOrder: [String]
    ) -> StyleStateBucket {
        return StyleStateBucket(
            selectedStyleID: styleID,
            requestedStyleURI: requestedStyleURI,
            loadedStyleURI: styleURI,
            tileSettings: parsedTileSettings,
            layerGroups: parsedLayerGroups,
            layerGroupOrder: parsedLayerGroupOrder
        )
    }

    func withLayerGroups(_ layerGroups: [String: LayerGroup]) -> StyleStateBucket {
        return StyleStateBucket(
            selectedStyleID: selectedStyleID,
            requestedStyleURI: requestedStyleURI,
            loadedStyleURI: loadedStyleURI,
            tileSettings: tileSettings,
            layerGroups: layerGroups,
            layerGroupOrder: layerGroupOrder
        )
    }

    var orderedLayerGroups: [LayerGroup] {
        resolveOrderedLayerGroups(
            layerGroups: layerGroups,
            layerGroupOrder: layerGroupOrder
        )
    }
}

func resolveOrderedLayerGroups(
    layerGroups: [String: LayerGroup],
    layerGroupOrder: [String]
) -> [LayerGroup] {
    var seenIDs = Set<String>()
    var orderedGroups: [LayerGroup] = []

    for groupID in layerGroupOrder {
        guard let group = layerGroups[groupID], seenIDs.insert(groupID).inserted else {
            continue
        }
        orderedGroups.append(group)
    }

    for groupID in layerGroups.keys.sorted() {
        guard let group = layerGroups[groupID], seenIDs.insert(groupID).inserted else {
            continue
        }
        orderedGroups.append(group)
    }

    return orderedGroups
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

enum MapLocationPermissionState: String, Equatable, Sendable, Codable {
    case notDetermined
    case restricted
    case denied
    case authorizedWhenInUse
    case authorizedAlways

    init(authorizationStatus: CLAuthorizationStatus) {
        switch authorizationStatus {
        case .notDetermined:
            self = .notDetermined
        case .restricted:
            self = .restricted
        case .denied:
            self = .denied
        case .authorizedWhenInUse:
            self = .authorizedWhenInUse
        case .authorizedAlways:
            self = .authorizedAlways
        @unknown default:
            self = .denied
        }
    }

    var isAuthorizedForMap: Bool {
        switch self {
        case .authorizedWhenInUse, .authorizedAlways:
            true
        case .notDetermined, .restricted, .denied:
            false
        }
    }

    var isAuthorizedForBackgroundRecording: Bool {
        self == .authorizedAlways
    }

    var isAuthorized: Bool {
        isAuthorizedForMap
    }
}

struct MapCurrentLocation: Equatable, Sendable, Codable {
    let latitude: Double
    let longitude: Double
    let timestamp: Date
    let capturedAtUptimeSeconds: TimeInterval?
    let horizontalAccuracyMeters: Double?
    let altitudeMeters: Double?
    let courseDegrees: Double?
    let speedMetersPerSecond: Double?
    let sourceDescription: String?

    init(
        latitude: Double,
        longitude: Double,
        timestamp: Date,
        capturedAtUptimeSeconds: TimeInterval? = nil,
        horizontalAccuracyMeters: Double? = nil,
        altitudeMeters: Double? = nil,
        courseDegrees: Double? = nil,
        speedMetersPerSecond: Double? = nil,
        sourceDescription: String? = nil
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.timestamp = timestamp
        self.capturedAtUptimeSeconds = capturedAtUptimeSeconds.flatMap { value in
            value.isFinite && value >= 0 ? value : nil
        }
        self.horizontalAccuracyMeters = horizontalAccuracyMeters.flatMap { value in
            value.isFinite && value >= 0 ? value : nil
        }
        self.altitudeMeters = altitudeMeters.flatMap { value in
            value.isFinite ? value : nil
        }
        self.courseDegrees = courseDegrees.flatMap { value in
            value.isFinite && value >= 0 ? value : nil
        }
        self.speedMetersPerSecond = speedMetersPerSecond.flatMap { value in
            value.isFinite && value >= 0 ? value : nil
        }
        self.sourceDescription = sourceDescription?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .nilIfEmpty
    }

    init(
        location: CLLocation,
        sourceDescription: String? = nil,
        capturedAtUptimeSeconds: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        self.init(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            timestamp: location.timestamp,
            capturedAtUptimeSeconds: capturedAtUptimeSeconds,
            horizontalAccuracyMeters: location.horizontalAccuracy,
            altitudeMeters: location.verticalAccuracy >= 0 ? location.altitude : nil,
            courseDegrees: location.course,
            speedMetersPerSecond: location.speed,
            sourceDescription: sourceDescription
        )
    }

    var hasResolvedProvider: Bool {
        sourceDescription != nil
    }

    var coordinateCopyText: String {
        String(format: "%.5f, %.5f", latitude, longitude)
    }

    var isUsableForInitialTracking: Bool {
        hasResolvedProvider &&
            latitude.isFinite && (-90...90).contains(latitude) &&
            longitude.isFinite && (-180...180).contains(longitude)
    }

    func isFresh(
        nowUptimeSeconds: TimeInterval,
        maxAgeSeconds: TimeInterval = MapLocationFreshnessPolicy.maximumAgeSeconds,
        maxAccuracyMeters: Double = MapLocationFreshnessPolicy.maximumAccuracyMeters
    ) -> Bool {
        MapLocationFreshnessPolicy.isFresh(
            locationProvider: sourceDescription,
            horizontalAccuracyMeters: horizontalAccuracyMeters,
            capturedAtUptimeSeconds: capturedAtUptimeSeconds,
            nowUptimeSeconds: nowUptimeSeconds,
            maxAgeSeconds: maxAgeSeconds,
            maxAccuracyMeters: maxAccuracyMeters
        )
    }
}

enum MapLocationFreshnessPolicy {
    static let maximumAgeSeconds: TimeInterval = 15
    static let maximumAccuracyMeters: Double = 100

    static func isFresh(
        locationProvider: String?,
        horizontalAccuracyMeters: Double?,
        capturedAtUptimeSeconds: TimeInterval?,
        nowUptimeSeconds: TimeInterval,
        maxAgeSeconds: TimeInterval = maximumAgeSeconds,
        maxAccuracyMeters: Double = maximumAccuracyMeters
    ) -> Bool {
        guard let provider = locationProvider?.trimmingCharacters(in: .whitespacesAndNewlines), !provider.isEmpty else {
            return false
        }
        guard let horizontalAccuracyMeters, horizontalAccuracyMeters.isFinite, horizontalAccuracyMeters <= maxAccuracyMeters else {
            return false
        }
        guard let capturedAtUptimeSeconds, capturedAtUptimeSeconds.isFinite, capturedAtUptimeSeconds > 0 else {
            return false
        }
        let ageSeconds = nowUptimeSeconds - capturedAtUptimeSeconds
        guard ageSeconds >= 0 else {
            return false
        }
        return ageSeconds <= maxAgeSeconds
    }
}

enum MapFollowMode: String, Equatable, Sendable, Codable {
    case none
    case tracking
    case trackingCompass

    var isTrackingActive: Bool {
        self != .none
    }

    var usesCompassHeading: Bool {
        self == .trackingCompass
    }

    func advancing() -> MapFollowMode {
        switch self {
        case .none:
            .tracking
        case .tracking:
            .trackingCompass
        case .trackingCompass:
            .none
        }
    }

    func resetting() -> MapFollowMode {
        .none
    }
}

struct MapPassiveLocationState: Equatable, Sendable, Codable {
    let isHealthy: Bool
    let restartToken: Int

    init(
        isHealthy: Bool = false,
        restartToken: Int = 0
    ) {
        self.isHealthy = isHealthy
        self.restartToken = max(0, restartToken)
    }

    func markingHealthy() -> MapPassiveLocationState {
        MapPassiveLocationState(isHealthy: true, restartToken: restartToken)
    }

    func markingFailure() -> MapPassiveLocationState {
        MapPassiveLocationState(isHealthy: false, restartToken: restartToken)
    }

    func syncingPermission(isAuthorized: Bool) -> MapPassiveLocationState {
        isAuthorized ? self : markingFailure()
    }

    func requestingRestartIfNeeded(hasPermission: Bool) -> MapPassiveLocationState {
        guard hasPermission, !isHealthy else {
            return self
        }
        return MapPassiveLocationState(
            isHealthy: isHealthy,
            restartToken: restartToken + 1
        )
    }
}

struct MapLocationState: Equatable, Sendable, Codable {
    let permission: MapLocationPermissionState
    let currentLocation: MapCurrentLocation?
    let passiveLocation: MapPassiveLocationState
    let followMode: MapFollowMode

    init(
        permission: MapLocationPermissionState = .notDetermined,
        currentLocation: MapCurrentLocation? = nil,
        passiveLocation: MapPassiveLocationState = MapPassiveLocationState(),
        followMode: MapFollowMode = .none
    ) {
        self.permission = permission
        self.currentLocation = currentLocation
        self.passiveLocation = passiveLocation
        self.followMode = followMode
    }

    var hasPermission: Bool {
        permission.isAuthorized
    }

    var hasResolvedLocation: Bool {
        currentLocation != nil
    }

    func updatingPermission(_ permission: MapLocationPermissionState) -> MapLocationState {
        MapLocationState(
            permission: permission,
            currentLocation: currentLocation,
            passiveLocation: passiveLocation.syncingPermission(isAuthorized: permission.isAuthorized),
            followMode: permission.isAuthorized ? followMode : .none
        )
    }

    func updatingCurrentLocation(_ currentLocation: MapCurrentLocation?) -> MapLocationState {
        MapLocationState(
            permission: permission,
            currentLocation: currentLocation,
            passiveLocation: passiveLocation,
            followMode: followMode
        )
    }

    func updatingPassiveLocation(_ passiveLocation: MapPassiveLocationState) -> MapLocationState {
        MapLocationState(
            permission: permission,
            currentLocation: currentLocation,
            passiveLocation: passiveLocation,
            followMode: followMode
        )
    }

    func updatingFollowMode(_ followMode: MapFollowMode) -> MapLocationState {
        MapLocationState(
            permission: permission,
            currentLocation: currentLocation,
            passiveLocation: passiveLocation,
            followMode: hasPermission ? followMode : .none
        )
    }
}

struct MapBearingBoxState: Equatable, Sendable, Codable {
    let isExpanded: Bool
    let compassHeadingDegrees: Double
    let camera: SavedMapCamera?
    let mapElevationMeters: Double?

    init(
        isExpanded: Bool = false,
        compassHeadingDegrees: Double = 0,
        camera: SavedMapCamera? = nil,
        mapElevationMeters: Double? = nil
    ) {
        self.isExpanded = isExpanded
        self.compassHeadingDegrees = MapBearingBoxState.normalizedHeading(compassHeadingDegrees)
        self.camera = camera
        self.mapElevationMeters = mapElevationMeters.flatMap { value in
            value.isFinite ? value : nil
        }
    }

    func togglingExpanded() -> MapBearingBoxState {
        MapBearingBoxState(
            isExpanded: !isExpanded,
            compassHeadingDegrees: compassHeadingDegrees,
            camera: camera,
            mapElevationMeters: mapElevationMeters
        )
    }

    func updatingCompassHeading(_ compassHeadingDegrees: Double) -> MapBearingBoxState {
        MapBearingBoxState(
            isExpanded: isExpanded,
            compassHeadingDegrees: compassHeadingDegrees,
            camera: camera,
            mapElevationMeters: mapElevationMeters
        )
    }

    func updatingCamera(_ camera: SavedMapCamera?) -> MapBearingBoxState {
        MapBearingBoxState(
            isExpanded: isExpanded,
            compassHeadingDegrees: compassHeadingDegrees,
            camera: camera,
            mapElevationMeters: mapElevationMeters
        )
    }

    func updatingMapElevation(_ mapElevationMeters: Double?) -> MapBearingBoxState {
        MapBearingBoxState(
            isExpanded: isExpanded,
            compassHeadingDegrees: compassHeadingDegrees,
            camera: camera,
            mapElevationMeters: mapElevationMeters
        )
    }

    static func normalizedHeading(_ heading: Double) -> Double {
        guard heading.isFinite else {
            return 0
        }
        let normalized = heading.truncatingRemainder(dividingBy: 360)
        return normalized >= 0 ? normalized : normalized + 360
    }
}

struct MapSceneRuntimeState {
    let selectedTarget: SelectedMapTarget?
    let offlineMetadata: OfflineRegionMetadata?
    let onlineStyleBucket: StyleStateBucket
    let offlineStyleBucket: StyleStateBucket
    let routeDisplay: MapRouteDisplayState
    let locationState: MapLocationState
    let bearingBoxState: MapBearingBoxState
    let mapReferences: MapSceneNativeMapReferences
    let cameraReferences: MapSceneCameraReferences

    init(
        selectedTarget: SelectedMapTarget?,
        offlineMetadata: OfflineRegionMetadata? = nil,
        onlineStyleBucket: StyleStateBucket = StyleStateBucket(),
        offlineStyleBucket: StyleStateBucket = StyleStateBucket(),
        routeDisplay: MapRouteDisplayState = MapRouteDisplayState(),
        locationState: MapLocationState = MapLocationState(),
        bearingBoxState: MapBearingBoxState = MapBearingBoxState(),
        mapReferences: MapSceneNativeMapReferences = MapSceneNativeMapReferences(),
        cameraReferences: MapSceneCameraReferences = MapSceneCameraReferences()
    ) {
        self.selectedTarget = selectedTarget
        self.offlineMetadata = offlineMetadata
        self.onlineStyleBucket = onlineStyleBucket
        self.offlineStyleBucket = offlineStyleBucket
        self.routeDisplay = routeDisplay
        self.locationState = locationState
        self.bearingBoxState = bearingBoxState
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
