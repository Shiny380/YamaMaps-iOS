import SwiftUI
#if canImport(MapLibre)
import CoreLocation
import MapLibre
#endif


func shouldWaitForOnlineMapAuthentication(
    mode: MapSceneMode,
    isSessionHealthy: Bool,
    hasStartedOnlineStyle: Bool
) -> Bool {
    mode == .online && !isSessionHealthy && !hasStartedOnlineStyle
}

func shouldReloadMapStyleAfterRecovery(
    requestedStyleURL: String?,
    canRequestStyle: Bool,
    isForeground: Bool,
    requestedNewStyle: Bool,
    resumed: Bool,
    authRecovered: Bool
) -> Bool {
    canRequestStyle && isForeground && !requestedNewStyle &&
        requestedStyleURL != nil && (resumed || authRecovered)
}

func mayRetryMapStyle(
    isForeground: Bool,
    canRequestStyle: Bool,
    requestedStyleURL: String?,
    attempts: Int
) -> Bool {
    isForeground && canRequestStyle && requestedStyleURL != nil && attempts < 3
}

struct MapSceneRenderSurfaceState: Equatable, Sendable {
    let mode: MapSceneMode
    let styleURLString: String?
    let canLoadOnlineStyle: Bool
    let hasStartedOnlineStyle: Bool
    let isForeground: Bool
    let initialCamera: SavedMapCamera
    let cameraAction: MapSceneCameraAction
    let regionOpenToken: String?
    let activeRegionBounds: RegionBounds?
    let offlineRegionDefinition: MapSceneOfflineRegionDefinition?
    let geometryCameraRequest: MapSceneGeometryCameraRequest?
    let layerGroups: [String: LayerGroup]
    let showsUserLocation: Bool
    let followMode: MapFollowMode
    let displayedRoutePoints: [RecordedTrackPoint]
    let isTrackingDisplayedRoute: Bool
    let activeRecordingPoints: [RecordedTrackPoint]

    init(
        input: MapSceneInput,
        displayedRoutePoints: [RecordedTrackPoint] = [],
        isTrackingDisplayedRoute: Bool = false,
        activeRecordingPoints: [RecordedTrackPoint] = [],
        geometryCameraRequest: MapSceneGeometryCameraRequest? = nil,
        canLoadOnlineStyle: Bool = true,
        hasStartedOnlineStyle: Bool = true,
        isForeground: Bool = true
    ) {
        self.mode = input.mode
        self.styleURLString = input.activeStyleURLString
        self.canLoadOnlineStyle = canLoadOnlineStyle
        self.hasStartedOnlineStyle = hasStartedOnlineStyle
        self.isForeground = isForeground
        self.initialCamera = input.initialCamera
        self.cameraAction = input.activeCameraAction
        self.regionOpenToken = input.regionOpenToken
        self.activeRegionBounds = input.activeRegionBounds
        self.offlineRegionDefinition = input.offlineRegionDefinition
        self.geometryCameraRequest = geometryCameraRequest
        self.layerGroups = input.layerGroups
        self.showsUserLocation = input.locationState.hasPermission
        self.followMode = input.locationState.followMode
        self.displayedRoutePoints = displayedRoutePoints
        self.isTrackingDisplayedRoute = isTrackingDisplayedRoute
        self.activeRecordingPoints = activeRecordingPoints
    }
}

func shouldFitAndLockRegionCamera(
    cameraAction: MapSceneCameraAction,
    activeRegionBounds: RegionBounds?
) -> Bool {
    guard activeRegionBounds != nil else {
        return false
    }

    switch cameraAction {
    case .fitBounds, .restore:
        return true
    case .none:
        return false
    }
}

func canApplyRegionOpenCameraFit(mapSize: CGSize) -> Bool {
    mapSize.width > 0 && mapSize.height > 0
}

let mapCameraPaddingPoints: CGFloat = 24

func shouldDeferGeometryCameraRequest(regionFitLockPending: Bool) -> Bool {
    regionFitLockPending
}

func shouldApplyCameraTargetBounds(
    force: Bool,
    activeRegionBounds: RegionBounds?,
    lastAppliedCameraTargetBounds: RegionBounds?
) -> Bool {
    force || activeRegionBounds != lastAppliedCameraTargetBounds
}

func shouldPublishCameraCallbacks(regionFitLockPending: Bool) -> Bool {
    !regionFitLockPending
}

func shouldApplyInitialMapCamera(
    force: Bool,
    lastAppliedCamera: SavedMapCamera?,
    initialCamera: SavedMapCamera,
    hasGeometryCameraRequest: Bool
) -> Bool {
    !hasGeometryCameraRequest && (force || lastAppliedCamera != initialCamera)
}

func isRegionOpenCameraPending(
    pendingRegionOpenToken: String?,
    regionOpenToken: String?,
    isFitLockPending: Bool
) -> Bool {
    guard isFitLockPending, let regionOpenToken else {
        return false
    }
    return pendingRegionOpenToken == regionOpenToken
}

func routeStartPoint(from points: [RecordedTrackPoint]) -> RecordedTrackPoint? {
    points.first
}

func routeEndPoint(from points: [RecordedTrackPoint]) -> RecordedTrackPoint? {
    points.count >= 2 ? points.last : nil
}

func activeRecordingLinePoints(from points: [RecordedTrackPoint]) -> [RecordedTrackPoint]? {
    points.count >= 2 ? points : nil
}

struct MapSceneRenderSurface: View {
    let state: MapSceneRenderSurfaceState
    @AppStorage(MapUIPreferencesStore.mapLabelDisplayModeKey)
    private var mapLabelDisplayMode: MapLabelDisplayMode = .nativeEnglish
    let mapBridge: OfflineRegionMapBridge?
    let drawingBridge: DrawingMapBridge?
    let onStyleLoaded: (String?, String?) -> Void
    let onMapViewReady: (MLNMapView) -> Void
    let onCameraChanged: (SavedMapCamera) -> Void
    let onCameraIdle: (SavedMapCamera) -> Void
    let onGeometryCameraApplied: (Int, SavedMapCamera) -> Void
    let onGesturePanBegan: () -> Void
    let height: CGFloat?
    let cornerRadius: CGFloat
    let showsBorder: Bool
    let showsModeBadge: Bool

    init(
        state: MapSceneRenderSurfaceState,
        mapBridge: OfflineRegionMapBridge? = nil,
        drawingBridge: DrawingMapBridge? = nil,
        height: CGFloat? = 280,
        cornerRadius: CGFloat = 12,
        showsBorder: Bool = true,
        showsModeBadge: Bool = true,
        onStyleLoaded: @escaping (String?, String?) -> Void = { _, _ in },
        onMapViewReady: @escaping (MLNMapView) -> Void = { _ in },
        onCameraChanged: @escaping (SavedMapCamera) -> Void = { _ in },
        onCameraIdle: @escaping (SavedMapCamera) -> Void = { _ in },
        onGeometryCameraApplied: @escaping (Int, SavedMapCamera) -> Void = { _, _ in },
        onGesturePanBegan: @escaping () -> Void = {}
    ) {
        self.state = state
        self.mapBridge = mapBridge
        self.drawingBridge = drawingBridge
        self.height = height
        self.cornerRadius = cornerRadius
        self.showsBorder = showsBorder
        self.showsModeBadge = showsModeBadge
        self.onStyleLoaded = onStyleLoaded
        self.onMapViewReady = onMapViewReady
        self.onCameraChanged = onCameraChanged
        self.onCameraIdle = onCameraIdle
        self.onGeometryCameraApplied = onGeometryCameraApplied
        self.onGesturePanBegan = onGesturePanBegan
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            mapBody

            if showsModeBadge {
                Text(state.mode.rawValue.capitalized)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.thinMaterial, in: Capsule())
                    .padding(12)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(FixedHeightModifier(height: height))
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            if showsBorder {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.quaternary)
            }
        }
        .accessibilityLabel("Map render surface")
    }

    @ViewBuilder
    private var mapBody: some View {
        #if canImport(MapLibre)
        if shouldWaitForOnlineMapAuthentication(
            mode: state.mode,
            isSessionHealthy: state.canLoadOnlineStyle,
            hasStartedOnlineStyle: state.hasStartedOnlineStyle
        ) {
            ProgressView("Restoring map…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            MapSceneNativeMapView(
                state: state,
                mapLabelDisplayMode: mapLabelDisplayMode,
                mapBridge: mapBridge,
                drawingBridge: drawingBridge,
                onStyleLoaded: onStyleLoaded,
                onMapViewReady: onMapViewReady,
                onCameraChanged: onCameraChanged,
                onCameraIdle: onCameraIdle,
                onGeometryCameraApplied: onGeometryCameraApplied,
                onGesturePanBegan: onGesturePanBegan
            )
        }
        #else
        Rectangle()
            .fill(.black.opacity(0.08))
        #endif
    }
}

private struct FixedHeightModifier: ViewModifier {
    let height: CGFloat?

    func body(content: Content) -> some View {
        if let height {
            content.frame(height: height)
        } else {
            content
        }
    }
}

#if canImport(MapLibre)
private let regionOpenCameraPadding = UIEdgeInsets(
    top: mapCameraPaddingPoints,
    left: mapCameraPaddingPoints,
    bottom: mapCameraPaddingPoints,
    right: mapCameraPaddingPoints
)
private let unlockedMinimumZoomLevel = 0.0
private let temporaryRegionFitMinimumZoomLevel = 1.0

private final class DisplayedRoutePolyline: MLNPolyline {}
private final class DisplayedRouteTrackingHalo: MLNPolyline {}
private final class DisplayedRouteStartPoint: MLNPointAnnotation {}
private final class ActiveRecordingStartPoint: MLNPointAnnotation {}
private final class DisplayedRouteEndPoint: MLNPointAnnotation {}
private let activeRecordingLineSourceIdentifier = "active-recording-line-source"
private let activeRecordingLineLayerIdentifier = "active-recording-line-layer"
private let routeStartMarkerImageReuseIdentifier = "route-start-marker"
private let routeEndMarkerImageReuseIdentifier = "route-end-marker"
private let routeStartMarkerImage = routeMarkerImage(color: .systemGreen)
private let routeEndMarkerImage = routeMarkerImage(
    color: UIColor(red: 1, green: 214 / 255, blue: 10 / 255, alpha: 1)
)

private func routeMarkerImage(color: UIColor) -> UIImage {
    let size = CGSize(width: 20, height: 20)
    return UIGraphicsImageRenderer(size: size).image { _ in
        color.setFill()
        UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).fill()
    }
}

private func deferMapStateUpdate(_ update: @escaping @MainActor () -> Void) {
    Task { @MainActor in
        update()
    }
}

private struct MapSceneNativeMapView: UIViewRepresentable {
    let state: MapSceneRenderSurfaceState
    let mapLabelDisplayMode: MapLabelDisplayMode
    let mapBridge: OfflineRegionMapBridge?
    let drawingBridge: DrawingMapBridge?
    let onStyleLoaded: (String?, String?) -> Void
    let onMapViewReady: (MLNMapView) -> Void
    let onCameraChanged: (SavedMapCamera) -> Void
    let onCameraIdle: (SavedMapCamera) -> Void
    let onGeometryCameraApplied: (Int, SavedMapCamera) -> Void
    let onGesturePanBegan: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onStyleLoaded: onStyleLoaded,
            onMapViewReady: onMapViewReady,
            onCameraChanged: onCameraChanged,
            onCameraIdle: onCameraIdle,
            onGeometryCameraApplied: onGeometryCameraApplied,
            onGesturePanBegan: onGesturePanBegan
        )
    }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(
            frame: .zero,
            styleURL: state.mode == .offline || state.canLoadOnlineStyle ? resolvedStyleURL : nil
        )
        mapView.delegate = context.coordinator
        mapBridge?.attach(mapView: mapView)
        drawingBridge?.attach(mapView: mapView)
        deferMapStateUpdate {
            onMapViewReady(mapView)
        }
        context.coordinator.apply(
            state, labelDisplayMode: mapLabelDisplayMode, to: mapView, force: true
        )
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        mapBridge?.attach(mapView: mapView)
        drawingBridge?.attach(mapView: mapView)
        context.coordinator.onStyleLoaded = onStyleLoaded
        context.coordinator.onMapViewReady = onMapViewReady
        context.coordinator.onCameraChanged = onCameraChanged
        context.coordinator.onCameraIdle = onCameraIdle
        context.coordinator.onGeometryCameraApplied = onGeometryCameraApplied
        context.coordinator.onGesturePanBegan = onGesturePanBegan
        context.coordinator.apply(
            state, labelDisplayMode: mapLabelDisplayMode, to: mapView, force: false
        )
    }

    static func dismantleUIView(_ mapView: MLNMapView, coordinator: Coordinator) {
        coordinator.stopStyleRecovery()
        mapView.delegate = nil
    }

    private var resolvedStyleURL: URL? {
        guard let styleURLString = state.styleURLString else {
            return nil
        }
        return URL(string: styleURLString)
    }

    @MainActor
    final class Coordinator: NSObject, MLNMapViewDelegate {
        var onStyleLoaded: (String?, String?) -> Void
        var onMapViewReady: (MLNMapView) -> Void
        var onCameraChanged: (SavedMapCamera) -> Void
        var onCameraIdle: (SavedMapCamera) -> Void
        var onGeometryCameraApplied: (Int, SavedMapCamera) -> Void
        var onGesturePanBegan: () -> Void

        private var desiredLayerGroups: [String: LayerGroup] = [:]
        private var lastAppliedStyleURLString: String?
        private var lastAcceptedStyleURLString: String?
        private var isForeground = false
        private var foregroundWasConfigured = false
        private var canLoadOnlineStyle = true
        private var currentMode: MapSceneMode = .online
        private var styleRecoveryGeneration = 0
        private var styleRecoveryAttempts = 0
        private var styleRecoveryTask: Task<Void, Never>?
        private var pendingFailureCheck = false
        private var lastAppliedLayerGroups: [String: LayerGroup] = [:]
        private var desiredLabelDisplayMode: MapLabelDisplayMode = .nativeEnglish
        private var appliedLabelDisplayMode: MapLabelDisplayMode?
        private weak var originalLabelStyle: MLNStyle?
        private var originalLabelStyleJSON: String?
        private var lastAppliedCamera: SavedMapCamera?
        private var lastAppliedOfflineDefinition: MapSceneOfflineRegionDefinition?
        private var lastAppliedRegionOpenToken: String?
        private var pendingRegionOpenToken: String?
        private var lastAppliedShowsUserLocation = false
        private var lastAppliedFollowMode: MapFollowMode = .none
        private var lastAppliedGeometryCameraRequestToken: Int?
        private var pendingGeometryCameraRequestToken: Int?
        private var lastAppliedDisplayedRoutePoints: [RecordedTrackPoint] = []
        private var lastAppliedIsTrackingDisplayedRoute = false
        private var lastAppliedActiveRecordingPoints: [RecordedTrackPoint] = []
        private var lastAppliedActiveRecordingStartPoint: RecordedTrackPoint?
        private var desiredActiveRecordingPoints: [RecordedTrackPoint] = []
        private weak var displayedRouteAnnotation: DisplayedRoutePolyline?
        private weak var displayedRouteTrackingHalo: DisplayedRouteTrackingHalo?
        private weak var displayedRouteStartAnnotation: DisplayedRouteStartPoint?
        private weak var activeRecordingStartAnnotation: ActiveRecordingStartPoint?
        private weak var displayedRouteEndAnnotation: DisplayedRouteEndPoint?
        private var lastAppliedCameraTargetBounds: RegionBounds?
        private var regionFitRequestVersion = 0
        private var isRegionFitLockPending = false
        private var deferredGeometryCameraRequest: MapSceneGeometryCameraRequest?

        init(
            onStyleLoaded: @escaping (String?, String?) -> Void,
            onMapViewReady: @escaping (MLNMapView) -> Void,
            onCameraChanged: @escaping (SavedMapCamera) -> Void,
            onCameraIdle: @escaping (SavedMapCamera) -> Void,
            onGeometryCameraApplied: @escaping (Int, SavedMapCamera) -> Void,
            onGesturePanBegan: @escaping () -> Void
        ) {
            self.onStyleLoaded = onStyleLoaded
            self.onMapViewReady = onMapViewReady
            self.onCameraChanged = onCameraChanged
            self.onCameraIdle = onCameraIdle
            self.onGeometryCameraApplied = onGeometryCameraApplied
            self.onGesturePanBegan = onGesturePanBegan
        }

        func apply(
            _ state: MapSceneRenderSurfaceState,
            labelDisplayMode: MapLabelDisplayMode,
            to mapView: MLNMapView,
            force: Bool
        ) {
            desiredLayerGroups = state.layerGroups
            desiredLabelDisplayMode = labelDisplayMode
            applyCameraTargetBounds(state.activeRegionBounds, to: mapView, force: force)

            let wasForeground = isForeground
            let wasAuthHealthy = canLoadOnlineStyle
            let wasConfigured = foregroundWasConfigured
            isForeground = state.isForeground
            foregroundWasConfigured = true
            canLoadOnlineStyle = state.canLoadOnlineStyle
            currentMode = state.mode

            // The app shell can exist for a cached user while Supabase restores its
            // session. Do not request a new authenticated online style until ready.
            let mayRequestStyle = state.mode == .offline || state.canLoadOnlineStyle
            let styleChanged = lastAppliedStyleURLString != state.styleURLString
            let requestedNewStyle = mayRequestStyle && (force || styleChanged)
            if !state.isForeground {
                stopStyleRecovery()
            }
            if requestedNewStyle {
                stopStyleRecovery()
                styleRecoveryGeneration &+= 1
                styleRecoveryAttempts = 0
                lastAcceptedStyleURLString = nil
                originalLabelStyle = nil
                originalLabelStyleJSON = nil
                appliedLabelDisplayMode = nil
                mapView.styleURL = state.styleURLString.flatMap(URL.init(string:))
                lastAppliedStyleURLString = state.styleURLString
                if state.isForeground && state.styleURLString != nil {
                    scheduleStyleCheck(on: mapView, after: .seconds(10))
                }
            }

            // A backgrounded map can lose a native style while retaining the same
            // style URL. Refresh on resume or restored authentication, preserving
            // the MLNMapView, camera and ambient tile cache.
            let resumed = wasConfigured && !wasForeground && state.isForeground
            let authRecovered = !wasAuthHealthy && state.canLoadOnlineStyle && state.mode == .online
            if shouldReloadMapStyleAfterRecovery(
                requestedStyleURL: state.styleURLString,
                canRequestStyle: mayRequestStyle,
                isForeground: state.isForeground,
                requestedNewStyle: requestedNewStyle,
                resumed: resumed,
                authRecovered: authRecovered
            ) {
                styleRecoveryAttempts = 0
                lastAcceptedStyleURLString = nil
                mapView.reloadStyle(nil)
                scheduleStyleCheck(on: mapView, after: .seconds(10))
            }

            // For an already loaded style, modify text only: no style reload or tile request.
            if appliedLabelDisplayMode != labelDisplayMode,
               let originalLabelStyleJSON,
               let currentStyle = mapView.style,
               currentStyle === originalLabelStyle {
                // Restoring the default from a custom mode must put the original
                // expressions back; a fresh default style needs no changes.
                let applied = applyMapLabelDisplay(
                    to: currentStyle,
                    originalStyleJSON: originalLabelStyleJSON,
                    mode: labelDisplayMode,
                    restoringDefault: labelDisplayMode == .nativeEnglish
                )
                if applied {
                    appliedLabelDisplayMode = labelDisplayMode
                }
            }

            if force || lastAppliedLayerGroups != state.layerGroups {
                applyLayerSettings(layerGroups: state.layerGroups, mapView: mapView)
                lastAppliedLayerGroups = state.layerGroups
            }

            if force || lastAppliedOfflineDefinition != state.offlineRegionDefinition {
                mapView.maximumZoomLevel = state.offlineRegionDefinition?.maximumZoom ?? 22
                lastAppliedOfflineDefinition = state.offlineRegionDefinition
            }

            if force || lastAppliedShowsUserLocation != state.showsUserLocation {
                mapView.showsUserLocation = state.showsUserLocation
                lastAppliedShowsUserLocation = state.showsUserLocation
            }

            let desiredTrackingMode = mapLibreTrackingMode(for: state.followMode)
            if force || lastAppliedFollowMode != state.followMode || mapView.userTrackingMode != desiredTrackingMode {
                mapView.userTrackingMode = desiredTrackingMode
                lastAppliedFollowMode = state.followMode
            }

            desiredActiveRecordingPoints = state.activeRecordingPoints

            if force || lastAppliedDisplayedRoutePoints != state.displayedRoutePoints || lastAppliedIsTrackingDisplayedRoute != state.isTrackingDisplayedRoute {
                applyDisplayedRouteOverlays(
                    state.displayedRoutePoints,
                    showsTrackingHalo: state.isTrackingDisplayedRoute,
                    to: mapView
                )
                lastAppliedDisplayedRoutePoints = state.displayedRoutePoints
                lastAppliedIsTrackingDisplayedRoute = state.isTrackingDisplayedRoute
            }

            if force || lastAppliedActiveRecordingPoints != state.activeRecordingPoints {
                applyActiveRecordingOverlay(state.activeRecordingPoints, to: mapView)
                lastAppliedActiveRecordingPoints = state.activeRecordingPoints
            }

            let shouldApplyRegionOpenCamera = force ||
                lastAppliedRegionOpenToken != state.regionOpenToken ||
                pendingRegionOpenToken == state.regionOpenToken
            if shouldApplyRegionOpenCamera {
                if isRegionOpenCameraPending(
                    pendingRegionOpenToken: pendingRegionOpenToken,
                    regionOpenToken: state.regionOpenToken,
                    isFitLockPending: isRegionFitLockPending
                ) {
                    return
                }

                let result = applyRegionOpenCamera(state, to: mapView) { [weak self] camera in
                    guard let self else {
                        return
                    }
                    self.pendingRegionOpenToken = nil
                    self.lastAppliedRegionOpenToken = state.regionOpenToken
                    self.lastAppliedCamera = camera
                    deferMapStateUpdate {
                        self.onCameraChanged(camera)
                        self.onCameraIdle(camera)
                    }
                }
                switch result {
                case let .applied(camera):
                    pendingRegionOpenToken = nil
                    lastAppliedRegionOpenToken = state.regionOpenToken
                    lastAppliedCamera = camera
                case .pending:
                    pendingRegionOpenToken = state.regionOpenToken
                }
                return
            }

            let shouldApplyGeometryCamera = force ||
                lastAppliedGeometryCameraRequestToken != state.geometryCameraRequest?.requestToken ||
                pendingGeometryCameraRequestToken == state.geometryCameraRequest?.requestToken
            if shouldApplyGeometryCamera,
               let geometryCameraRequest = state.geometryCameraRequest {
                switch applyGeometryCameraRequest(geometryCameraRequest, to: mapView) {
                case let .applied(camera):
                    pendingGeometryCameraRequestToken = nil
                    lastAppliedGeometryCameraRequestToken = geometryCameraRequest.requestToken
                    lastAppliedCamera = camera
                    deferMapStateUpdate {
                        self.onGeometryCameraApplied(geometryCameraRequest.requestToken, camera)
                    }
                case .deferred:
                    pendingGeometryCameraRequestToken = nil
                    lastAppliedGeometryCameraRequestToken = geometryCameraRequest.requestToken
                case .pending:
                    pendingGeometryCameraRequestToken = geometryCameraRequest.requestToken
                }
                return
            }

            if shouldApplyInitialMapCamera(
                force: force,
                lastAppliedCamera: lastAppliedCamera,
                initialCamera: state.initialCamera,
                hasGeometryCameraRequest: state.geometryCameraRequest != nil
            ) {
                applyCamera(state.initialCamera, to: mapView)
                lastAppliedCamera = state.initialCamera
            }
        }


        func stopStyleRecovery() {
            styleRecoveryTask?.cancel()
            styleRecoveryTask = nil
            pendingFailureCheck = false
        }

        private func scheduleStyleCheck(
            on mapView: MLNMapView,
            after delay: Duration,
            causedByFailure: Bool = false
        ) {
            // A burst of MapLibre resource errors must not postpone the same retry indefinitely.
            if causedByFailure && pendingFailureCheck {
                return
            }
            stopStyleRecovery()
            guard isForeground, lastAppliedStyleURLString != nil else { return }
            pendingFailureCheck = causedByFailure
            let generation = styleRecoveryGeneration
            let requestedStyleURL = lastAppliedStyleURLString
            styleRecoveryTask = Task { @MainActor [weak self, weak mapView] in
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
                guard !Task.isCancelled,
                      let self, let mapView,
                      self.isForeground,
                      self.styleRecoveryGeneration == generation,
                      self.lastAppliedStyleURLString == requestedStyleURL else {
                    return
                }
                self.pendingFailureCheck = false
                if self.lastAcceptedStyleURLString == requestedStyleURL,
                   mapView.style != nil {
                    return
                }
                self.retryStyle(on: mapView)
            }
        }

        private func retryStyle(on mapView: MLNMapView) {
            guard mayRetryMapStyle(
                isForeground: isForeground,
                canRequestStyle: currentMode == .offline || canLoadOnlineStyle,
                requestedStyleURL: lastAppliedStyleURLString,
                attempts: styleRecoveryAttempts
            ) else {
                if styleRecoveryAttempts >= 3 {
                    NSLog("Yama MapLibre: style recovery exhausted for %@", lastAppliedStyleURLString ?? "unknown")
                }
                return
            }

            styleRecoveryAttempts += 1
            lastAcceptedStyleURLString = nil
            NSLog("Yama MapLibre: retrying style load (%ld/3)", styleRecoveryAttempts)
            mapView.reloadStyle(nil)
            let backoff: Duration = styleRecoveryAttempts == 1 ? .seconds(10) :
                styleRecoveryAttempts == 2 ? .seconds(12) : .seconds(15)
            scheduleStyleCheck(on: mapView, after: backoff)
        }

        func mapViewDidFailLoadingMap(_ mapView: MLNMapView, withError error: Error) {
            NSLog("Yama MapLibre: load failure: %@", error.localizedDescription)
            // Tile failures need not invalidate an otherwise usable native style.
            guard mapView.style == nil ||
                  lastAcceptedStyleURLString != lastAppliedStyleURLString else {
                return
            }
            scheduleStyleCheck(on: mapView, after: failureBackoff, causedByFailure: true)
        }

        private var failureBackoff: Duration {
            switch styleRecoveryAttempts {
            case 0: .milliseconds(750)
            case 1: .seconds(2)
            default: .seconds(4)
            }
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            let styleURI = mapView.styleURL?.absoluteString
            guard styleURI == lastAppliedStyleURLString else { return }
            let styleJSON = style.styleJSON
            if currentMode == .online && !isUsableOnlineStyleJSON(styleJSON) {
                NSLog("Yama MapLibre: online style metadata missing or invalid; scheduling recovery")
                lastAcceptedStyleURLString = nil
                scheduleStyleCheck(on: mapView, after: failureBackoff, causedByFailure: true)
                return
            }
            lastAcceptedStyleURLString = styleURI
            styleRecoveryAttempts = 0
            stopStyleRecovery()
            // Capture unmodified expressions before any customisation. Cached/offline
            // styles without yama:localizable metadata are left as authored.
            originalLabelStyle = style
            originalLabelStyleJSON = styleJSON
            appliedLabelDisplayMode = nil

            applyLayerSettings(layerGroups: desiredLayerGroups, mapView: mapView)
            lastAppliedLayerGroups = desiredLayerGroups
            let applied = applyMapLabelDisplay(
                to: style,
                originalStyleJSON: styleJSON,
                mode: desiredLabelDisplayMode
            )
            if applied {
                appliedLabelDisplayMode = desiredLabelDisplayMode
            }
            applyActiveRecordingOverlay(
                desiredActiveRecordingPoints,
                to: mapView,
                refreshStartMarker: true
            )

            deferMapStateUpdate {
                self.onStyleLoaded(styleURI, styleJSON)
            }
        }

        func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            let isGesturePan = (reason.rawValue & (1 << 2)) != 0
            let isProgrammatic = (reason.rawValue & (1 << 0)) != 0
            guard isGesturePan, !isProgrammatic else {
                return
            }
            deferMapStateUpdate {
                self.onGesturePanBegan()
            }
        }

        func mapView(_ mapView: MLNMapView, regionIsChangingWith reason: MLNCameraChangeReason) {
            guard shouldPublishCameraCallbacks(regionFitLockPending: isRegionFitLockPending) else {
                return
            }
            let camera = visibleCamera(on: mapView)
            deferMapStateUpdate {
                self.onCameraChanged(camera)
            }
        }

        func mapView(_ mapView: MLNMapView, regionDidChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            guard shouldPublishCameraCallbacks(regionFitLockPending: isRegionFitLockPending) else {
                return
            }
            let camera = visibleCamera(on: mapView)
            lastAppliedCamera = camera
            deferMapStateUpdate {
                self.onCameraIdle(camera)
            }
        }


        func mapView(_ mapView: MLNMapView, imageFor annotation: MLNAnnotation) -> MLNAnnotationImage? {
            switch annotation {
            case is DisplayedRouteStartPoint, is ActiveRecordingStartPoint:
                return mapView.dequeueReusableAnnotationImage(withIdentifier: routeStartMarkerImageReuseIdentifier)
                    ?? MLNAnnotationImage(
                        image: routeStartMarkerImage,
                        reuseIdentifier: routeStartMarkerImageReuseIdentifier
                    )
            case is DisplayedRouteEndPoint:
                return mapView.dequeueReusableAnnotationImage(withIdentifier: routeEndMarkerImageReuseIdentifier)
                    ?? MLNAnnotationImage(
                        image: routeEndMarkerImage,
                        reuseIdentifier: routeEndMarkerImageReuseIdentifier
                    )
            default:
                return nil
            }
        }

        func mapView(_ mapView: MLNMapView, strokeColorForShapeAnnotation annotation: MLNShape) -> UIColor {
            switch annotation {
            case is DisplayedRouteTrackingHalo:
                return UIColor(
                    red: CGFloat(LineTrackingVisualStyle.haloRed),
                    green: CGFloat(LineTrackingVisualStyle.haloGreen),
                    blue: CGFloat(LineTrackingVisualStyle.haloBlue),
                    alpha: 1
                )
            case is DisplayedRoutePolyline:
                return .systemTeal
            default:
                return .systemBlue
            }
        }

        func mapView(_ mapView: MLNMapView, lineWidthForPolylineAnnotation annotation: MLNPolyline) -> CGFloat {
            switch annotation {
            case is DisplayedRouteTrackingHalo:
                return CGFloat(LineTrackingVisualStyle.haloWidth)
            case is DisplayedRoutePolyline:
                return 3
            default:
                return 3
            }
        }

        private func applyDisplayedRouteOverlays(
            _ points: [RecordedTrackPoint],
            showsTrackingHalo: Bool,
            to mapView: MLNMapView
        ) {
            applyPolyline(
                showsTrackingHalo ? points : [],
                to: &displayedRouteTrackingHalo,
                on: mapView,
                makeAnnotation: { coordinates, count in
                    DisplayedRouteTrackingHalo(coordinates: coordinates, count: count)
                }
            )
            applyPolyline(
                points,
                to: &displayedRouteAnnotation,
                on: mapView,
                makeAnnotation: { coordinates, count in
                    DisplayedRoutePolyline(coordinates: coordinates, count: count)
                }
            )
            applyRoutePoint(
                points,
                to: &displayedRouteStartAnnotation,
                on: mapView,
                point: routeStartPoint,
                makeAnnotation: DisplayedRouteStartPoint.init
            )
            applyRoutePoint(
                points,
                to: &displayedRouteEndAnnotation,
                on: mapView,
                point: routeEndPoint,
                makeAnnotation: DisplayedRouteEndPoint.init
            )
        }

        private func applyActiveRecordingOverlay(
            _ points: [RecordedTrackPoint],
            to mapView: MLNMapView,
            refreshStartMarker: Bool = false
        ) {
            guard let source = activeRecordingLineSource(on: mapView) else {
                return
            }

            source.shape = activeRecordingLineShape(from: points)

            let startPoint = routeStartPoint(from: points)
            guard refreshStartMarker || lastAppliedActiveRecordingStartPoint != startPoint else {
                return
            }
            applyRoutePoint(
                points,
                to: &activeRecordingStartAnnotation,
                on: mapView,
                point: routeStartPoint,
                makeAnnotation: ActiveRecordingStartPoint.init
            )
            lastAppliedActiveRecordingStartPoint = startPoint
        }

        private func activeRecordingLineSource(on mapView: MLNMapView) -> MLNShapeSource? {
            guard let style = mapView.style else {
                return nil
            }

            let source: MLNShapeSource
            if let existingSource = style.source(withIdentifier: activeRecordingLineSourceIdentifier) as? MLNShapeSource {
                source = existingSource
            } else {
                source = MLNShapeSource(
                    identifier: activeRecordingLineSourceIdentifier,
                    shape: nil,
                    options: nil
                )
                style.addSource(source)
            }

            if style.layer(withIdentifier: activeRecordingLineLayerIdentifier) == nil {
                let layer = MLNLineStyleLayer(
                    identifier: activeRecordingLineLayerIdentifier,
                    source: source
                )
                layer.lineColor = NSExpression(forConstantValue: UIColor.systemRed)
                layer.lineWidth = NSExpression(forConstantValue: 4)
                style.addLayer(layer)
            }

            return source
        }

        private func activeRecordingLineShape(
            from points: [RecordedTrackPoint]
        ) -> MLNPolyline? {
            guard let linePoints = activeRecordingLinePoints(from: points) else {
                return nil
            }

            var coordinates = linePoints.map {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
            return coordinates.withUnsafeMutableBufferPointer { buffer in
                MLNPolyline(coordinates: buffer.baseAddress!, count: UInt(buffer.count))
            }
        }

        private func applyRoutePoint<T: MLNPointAnnotation>(
            _ points: [RecordedTrackPoint],
            to annotation: inout T?,
            on mapView: MLNMapView,
            point: ([RecordedTrackPoint]) -> RecordedTrackPoint?,
            makeAnnotation: () -> T
        ) {
            if let existing = annotation {
                mapView.removeAnnotation(existing)
                annotation = nil
            }
            guard let point = point(points) else {
                return
            }
            let annotationPoint = makeAnnotation()
            annotationPoint.coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            annotation = annotationPoint
            mapView.addAnnotation(annotationPoint)
        }

        private func applyPolyline<T: MLNPolyline>(
            _ points: [RecordedTrackPoint],
            to annotation: inout T?,
            on mapView: MLNMapView,
            makeAnnotation: (_ coordinates: UnsafeMutablePointer<CLLocationCoordinate2D>, _ count: UInt) -> T
        ) {
            if let existing = annotation {
                mapView.removeAnnotation(existing)
                annotation = nil
            }
            guard points.count >= 2 else {
                return
            }
            var coordinates = points.map {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
            let polyline = coordinates.withUnsafeMutableBufferPointer { buffer in
                makeAnnotation(buffer.baseAddress!, UInt(buffer.count))
            }
            annotation = polyline
            mapView.addAnnotation(polyline)
        }

        private func captureCamera(from mapView: MLNMapView) -> SavedMapCamera {
            SavedMapCamera(
                latitude: mapView.centerCoordinate.latitude,
                longitude: mapView.centerCoordinate.longitude,
                zoom: mapView.zoomLevel,
                bearing: mapView.direction,
                pitch: Double(mapView.camera.pitch)
            )
        }

        private enum RegionOpenCameraApplicationResult {
            case applied(SavedMapCamera)
            case pending
        }

        private func applyRegionOpenCamera(
            _ state: MapSceneRenderSurfaceState,
            to mapView: MLNMapView,
            onFitLockComplete: @escaping (SavedMapCamera) -> Void
        ) -> RegionOpenCameraApplicationResult {
            let shouldFitAndLock = shouldFitAndLockRegionCamera(
                cameraAction: state.cameraAction,
                activeRegionBounds: state.activeRegionBounds
            )
            if shouldFitAndLock && !canApplyRegionOpenCameraFit(mapSize: mapView.bounds.size) {
                return .pending
            }

            if shouldFitAndLock, let activeRegionBounds = state.activeRegionBounds {
                // Fit first to derive region minimum zoom, then restore saved camera if present.
                let cameraToRestore: SavedMapCamera?
                if case let .restore(savedCamera) = state.cameraAction {
                    cameraToRestore = savedCamera
                } else {
                    cameraToRestore = nil
                }
                fitAndLockMapCamera(
                    to: activeRegionBounds,
                    restoring: cameraToRestore,
                    on: mapView,
                    onComplete: onFitLockComplete
                )
                return .pending
            } else {
                if state.activeRegionBounds == nil {
                    resetRegionZoomLock(on: mapView)
                }
                if case let .restore(savedCamera) = state.cameraAction {
                    applyCamera(savedCamera, to: mapView)
                }
            }

            return .applied(captureCamera(from: mapView))
        }

        private func applyCamera(_ camera: SavedMapCamera, to mapView: MLNMapView) {
            mapView.setCenter(
                CLLocationCoordinate2D(latitude: camera.latitude, longitude: camera.longitude),
                zoomLevel: camera.zoom,
                direction: camera.bearing,
                animated: false,
                completionHandler: nil
            )
            syncPitch(camera.pitch, on: mapView)
        }

        private enum GeometryCameraApplicationResult {
            case applied(SavedMapCamera)
            case deferred
            case pending
        }

        private func applyGeometryCameraRequest(
            _ request: MapSceneGeometryCameraRequest,
            to mapView: MLNMapView
        ) -> GeometryCameraApplicationResult {
            if request.target.shouldFitBounds, mapView.bounds.size.width <= 0 || mapView.bounds.size.height <= 0 {
                return .pending
            }

            if shouldDeferGeometryCameraRequest(regionFitLockPending: isRegionFitLockPending) {
                deferredGeometryCameraRequest = request
                return .deferred
            }

            if request.target.shouldFitBounds, let bounds = request.target.bounds {
                mapView.setVisibleCoordinateBounds(
                    bounds.mapLibreCoordinateBounds,
                    edgePadding: regionOpenCameraPadding,
                    animated: false,
                    completionHandler: nil
                )
            } else {
                mapView.setCenter(
                    CLLocationCoordinate2D(
                        latitude: request.target.focusPoint.latitude,
                        longitude: request.target.focusPoint.longitude
                    ),
                    animated: false
                )
            }
            return .applied(captureCamera(from: mapView))
        }

        private func fitAndLockMapCamera(
            to bounds: RegionBounds,
            restoring cameraToRestore: SavedMapCamera?,
            on mapView: MLNMapView,
            onComplete: @escaping (SavedMapCamera) -> Void
        ) {
            regionFitRequestVersion &+= 1
            let fitRequestVersion = regionFitRequestVersion
            isRegionFitLockPending = true
            mapView.minimumZoomLevel = temporaryRegionFitMinimumZoomLevel
            mapView.setVisibleCoordinateBounds(
                bounds.mapLibreCoordinateBounds,
                edgePadding: regionOpenCameraPadding,
                animated: false
            ) { [weak self, weak mapView] in
                guard let self,
                      let mapView,
                      fitRequestVersion == self.regionFitRequestVersion else {
                    return
                }
                mapView.minimumZoomLevel = mapView.zoomLevel
                if let cameraToRestore {
                    self.applyCamera(cameraToRestore, to: mapView)
                }
                let completedCamera = self.captureCamera(from: mapView)
                self.isRegionFitLockPending = false
                onComplete(completedCamera)
                if let deferredGeometryCameraRequest = self.deferredGeometryCameraRequest {
                    self.deferredGeometryCameraRequest = nil
                    if case let .applied(camera) = self.applyGeometryCameraRequest(
                        deferredGeometryCameraRequest,
                        to: mapView
                    ) {
                        self.lastAppliedCamera = camera
                        deferMapStateUpdate {
                            self.onGeometryCameraApplied(deferredGeometryCameraRequest.requestToken, camera)
                        }
                    }
                }
            }
        }

        private func resetRegionZoomLock(on mapView: MLNMapView) {
            regionFitRequestVersion &+= 1
            isRegionFitLockPending = false
            deferredGeometryCameraRequest = nil
            mapView.minimumZoomLevel = unlockedMinimumZoomLevel
        }

        private func applyCameraTargetBounds(
            _ bounds: RegionBounds?,
            to mapView: MLNMapView,
            force: Bool
        ) {
            guard shouldApplyCameraTargetBounds(
                force: force,
                activeRegionBounds: bounds,
                lastAppliedCameraTargetBounds: lastAppliedCameraTargetBounds
            ) else {
                return
            }

            if let bounds {
                mapView.cameraTargetBounds = bounds.mapLibreCoordinateBounds
            } else {
                mapView.resetCameraTargetBounds()
            }
            lastAppliedCameraTargetBounds = bounds
        }

        private func visibleCamera(on mapView: MLNMapView) -> SavedMapCamera {
            captureCamera(from: mapView)
        }

        private func syncPitch(_ pitch: Double, on mapView: MLNMapView) {
            let updatedMapCamera = mapView.camera.copy() as? MLNMapCamera ?? MLNMapCamera()
            updatedMapCamera.pitch = CGFloat(pitch)
            mapView.camera = updatedMapCamera
        }

        private func mapLibreTrackingMode(for followMode: MapFollowMode) -> MLNUserTrackingMode {
            switch followMode {
            case .none:
                .none
            case .tracking:
                .follow
            case .trackingCompass:
                .followWithHeading
            }
        }
    }
}

private extension RegionBounds {
    var mapLibreCoordinateBounds: MLNCoordinateBounds {
        MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: south, longitude: west),
            ne: CLLocationCoordinate2D(latitude: north, longitude: east)
        )
    }
}

#endif
