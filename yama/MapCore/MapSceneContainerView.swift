import Foundation

struct MapSceneInput: Equatable, Sendable {
    let selectedTarget: SelectedMapTarget?
    let regionNavigationNonce: Int
    let baseMapStyles: [MapStyle]
    let hasServerConnectionIssue: Bool
    let onlineRegionOpenEffect: OnlineRegionOpenEffectState?
    let offlineRegionOpenEffect: OfflineRegionOpenEffectState?
    let routeDisplay: MapRouteDisplayState
    let pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?
    let pendingExternalOpenRequest: PendingExternalMapOpenRequest?
    let resolvedOpenAction: ResolvedMapSceneOpenAction?
    let initialCamera: SavedMapCamera
    let tileSources: [String: TileSource]
    let layerGroups: [String: LayerGroup]
    let orderedLayerGroups: [LayerGroup]
    let uiState: MapSceneUIState
    let locationState: MapLocationState
    let bearingBoxState: MapBearingBoxState
    let isActionDockExpanded: Bool
    let currentCanvasName: String?
    let lineTrackingDisplay: String?
    let isLineTrackingActive: Bool
    let isRecordingStarted: Bool
    let isRecordingPaused: Bool
    let isFreehandActive: Bool

    init(
        selectedTarget: SelectedMapTarget?,
        regionNavigationNonce: Int,
        baseMapStyles: [MapStyle],
        hasServerConnectionIssue: Bool,
        onlineRegionOpenEffect: OnlineRegionOpenEffectState?,
        offlineRegionOpenEffect: OfflineRegionOpenEffectState?,
        routeDisplay: MapRouteDisplayState,
        pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?,
        pendingExternalOpenRequest: PendingExternalMapOpenRequest?,
        resolvedOpenAction: ResolvedMapSceneOpenAction?,
        initialCamera: SavedMapCamera,
        tileSources: [String: TileSource] = [:],
        layerGroups: [String: LayerGroup] = [:],
        layerGroupOrder: [String] = [],
        orderedLayerGroups: [LayerGroup]? = nil,
        uiState: MapSceneUIState = MapSceneUIState(),
        locationState: MapLocationState = MapLocationState(),
        bearingBoxState: MapBearingBoxState = MapBearingBoxState(),
        isActionDockExpanded: Bool = false,
        currentCanvasName: String? = nil,
        lineTrackingDisplay: String? = nil,
        isLineTrackingActive: Bool = false,
        isRecordingStarted: Bool = false,
        isRecordingPaused: Bool = false,
        isFreehandActive: Bool = false
    ) {
        self.selectedTarget = selectedTarget
        self.regionNavigationNonce = regionNavigationNonce
        self.baseMapStyles = baseMapStyles
        self.hasServerConnectionIssue = hasServerConnectionIssue
        self.onlineRegionOpenEffect = onlineRegionOpenEffect
        self.offlineRegionOpenEffect = offlineRegionOpenEffect
        self.routeDisplay = routeDisplay
        self.pendingLibraryOpenRequest = pendingLibraryOpenRequest
        self.pendingExternalOpenRequest = pendingExternalOpenRequest
        self.resolvedOpenAction = resolvedOpenAction
        self.initialCamera = initialCamera
        self.tileSources = tileSources
        self.layerGroups = layerGroups
        self.orderedLayerGroups = orderedLayerGroups ?? resolveOrderedLayerGroups(
            layerGroups: layerGroups,
            layerGroupOrder: layerGroupOrder
        )
        self.uiState = uiState
        self.locationState = locationState
        self.bearingBoxState = bearingBoxState
        self.isActionDockExpanded = isActionDockExpanded
        self.currentCanvasName = currentCanvasName
        let normalizedLineTrackingDisplay = lineTrackingDisplay?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.lineTrackingDisplay = normalizedLineTrackingDisplay?.isEmpty == false ? normalizedLineTrackingDisplay : nil
        self.isLineTrackingActive = isLineTrackingActive
        self.isRecordingStarted = isRecordingStarted
        self.isRecordingPaused = isRecordingPaused
        self.isFreehandActive = isFreehandActive
    }
}

extension MapSceneInput {
    func copy(
        selectedTarget: SelectedMapTarget? = nil,
        regionNavigationNonce: Int? = nil,
        baseMapStyles: [MapStyle]? = nil,
        hasServerConnectionIssue: Bool? = nil,
        onlineRegionOpenEffect: OnlineRegionOpenEffectState?? = nil,
        offlineRegionOpenEffect: OfflineRegionOpenEffectState?? = nil,
        routeDisplay: MapRouteDisplayState? = nil,
        pendingLibraryOpenRequest: PendingLibraryMapOpenRequest?? = nil,
        pendingExternalOpenRequest: PendingExternalMapOpenRequest?? = nil,
        resolvedOpenAction: ResolvedMapSceneOpenAction?? = nil,
        initialCamera: SavedMapCamera? = nil,
        tileSources: [String: TileSource]? = nil,
        layerGroups: [String: LayerGroup]? = nil,
        orderedLayerGroups: [LayerGroup]? = nil,
        uiState: MapSceneUIState? = nil,
        locationState: MapLocationState? = nil,
        bearingBoxState: MapBearingBoxState? = nil,
        isActionDockExpanded: Bool? = nil,
        currentCanvasName: String?? = nil,
        lineTrackingDisplay: String?? = nil,
        isLineTrackingActive: Bool? = nil,
        isRecordingStarted: Bool? = nil,
        isRecordingPaused: Bool? = nil,
        isFreehandActive: Bool? = nil
    ) -> MapSceneInput {
        MapSceneInput(
            selectedTarget: selectedTarget ?? self.selectedTarget,
            regionNavigationNonce: regionNavigationNonce ?? self.regionNavigationNonce,
            baseMapStyles: baseMapStyles ?? self.baseMapStyles,
            hasServerConnectionIssue: hasServerConnectionIssue ?? self.hasServerConnectionIssue,
            onlineRegionOpenEffect: onlineRegionOpenEffect ?? self.onlineRegionOpenEffect,
            offlineRegionOpenEffect: offlineRegionOpenEffect ?? self.offlineRegionOpenEffect,
            routeDisplay: routeDisplay ?? self.routeDisplay,
            pendingLibraryOpenRequest: pendingLibraryOpenRequest ?? self.pendingLibraryOpenRequest,
            pendingExternalOpenRequest: pendingExternalOpenRequest ?? self.pendingExternalOpenRequest,
            resolvedOpenAction: resolvedOpenAction ?? self.resolvedOpenAction,
            initialCamera: initialCamera ?? self.initialCamera,
            tileSources: tileSources ?? self.tileSources,
            layerGroups: layerGroups ?? self.layerGroups,
            orderedLayerGroups: orderedLayerGroups ?? self.orderedLayerGroups,
            uiState: uiState ?? self.uiState,
            locationState: locationState ?? self.locationState,
            bearingBoxState: bearingBoxState ?? self.bearingBoxState,
            isActionDockExpanded: isActionDockExpanded ?? self.isActionDockExpanded,
            currentCanvasName: currentCanvasName ?? self.currentCanvasName,
            lineTrackingDisplay: lineTrackingDisplay ?? self.lineTrackingDisplay,
            isLineTrackingActive: isLineTrackingActive ?? self.isLineTrackingActive,
            isRecordingStarted: isRecordingStarted ?? self.isRecordingStarted,
            isRecordingPaused: isRecordingPaused ?? self.isRecordingPaused,
            isFreehandActive: isFreehandActive ?? self.isFreehandActive
        )
    }

    var mode: MapSceneMode {
        switch selectedTarget {
        case .offline:
            .offline
        case .online, .none:
            .online
        }
    }

    var isOnlineTargetSelected: Bool {
        selectedTarget?.kind == .online
    }

    var activeStyleSelection: ResolvedStyleSelection? {
        switch selectedTarget {
        case .online:
            onlineRegionOpenEffect?.styleSelection
        case .offline:
            offlineRegionOpenEffect?.styleSelection
        case nil:
            nil
        }
    }


    var activeStyleURLString: String? {
        activeStyleSelection?.styleURI
    }

    var activeCameraAction: MapSceneCameraAction {
        switch selectedTarget {
        case .online:
            onlineRegionOpenEffect?.cameraAction ?? .none
        case .offline:
            offlineRegionOpenEffect?.cameraAction ?? .none
        case nil:
            .none
        }
    }

    var regionOpenToken: String? {
        switch selectedTarget {
        case .online:
            onlineRegionOpenEffect.map { "\($0.mapOpenKey.rawValue)#\(regionNavigationNonce)" }
        case .offline:
            offlineRegionOpenEffect.map { "\($0.mapOpenKey.rawValue)#\(regionNavigationNonce)" }
        case nil:
            nil
        }
    }

    var activeRegionBounds: RegionBounds? {
        switch selectedTarget {
        case .online:
            onlineRegionOpenEffect?.bounds
        case .offline:
            offlineRegionOpenEffect?.definition?.bounds ?? offlineRegionOpenEffect?.metadata.bounds
        case nil:
            nil
        }
    }

    var offlineRegionDefinition: MapSceneOfflineRegionDefinition? {
        offlineRegionOpenEffect?.definition
    }

    var activeRegionName: String? {
        switch selectedTarget {
        case .online:
            onlineRegionOpenEffect?.activeRegionName
        case .offline:
            offlineRegionOpenEffect?.activeRegionName
        case nil:
            nil
        }
    }

    var showsConnectionBanner: Bool {
        hasServerConnectionIssue && isOnlineTargetSelected
    }

    var selectedTargetSummary: String {
        switch selectedTarget {
        case let .online(target):
            "Online · \(target.regionID)"
        case let .offline(target):
            "Offline · \(target.offlineRegionID)"
        case nil:
            "None"
        }
    }
}
