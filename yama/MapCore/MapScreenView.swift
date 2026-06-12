import CoreLocation
import SwiftUI

struct MapScreenView: View {
    let input: MapSceneInput
    let selectedOnlineRegion: NavRegion?
    let currentAllowLayering: Bool
    let selectionColor: Color
    let onBack: () -> Void
    let onPresentSheet: (MapSceneSheet?) -> Void
    let onBaseMapSelected: (MapStyle) -> Void
    let onLayerVisibilityChange: (String, Bool) -> Void
    let onLayerOpacityChange: (String, Double) -> Void
    let onAllowLayeringChange: (Bool) -> Void
    let onActivityStateChange: (MapActivityState) -> Void
    let onCreateOfflineRegion: (OfflineRegionSelection, Double, [String]) async -> Void
    let onStyleLoaded: (String?, String?) -> Void

    @State private var authorizationController = MapLocationAuthorizationController()
    @State private var locationInteractionState = MapLocationInteractionState()
    @State private var observedCamera: SavedMapCamera?
    @State private var requestedCamera: SavedMapCamera?
    @State private var pendingProgrammaticCamera: SavedMapCamera?
    @State private var bearingBoxCamera: SavedMapCamera?
    @State private var toastMessage: String?
    @State private var offlineRegionSelection = OfflineRegionSelectionDraft()
    @State private var offlineRegionMapBridge = OfflineRegionMapBridge()

    private var liveInput: MapSceneInput {
        MapSceneInput(
            selectedTarget: input.selectedTarget,
            regionNavigationNonce: input.regionNavigationNonce,
            baseMapStyles: input.baseMapStyles,
            hasServerConnectionIssue: input.hasServerConnectionIssue,
            onlineRegionOpenEffect: input.onlineRegionOpenEffect,
            offlineRegionOpenEffect: input.offlineRegionOpenEffect,
            routeDisplay: input.routeDisplay,
            pendingLibraryOpenRequest: input.pendingLibraryOpenRequest,
            pendingExternalOpenRequest: input.pendingExternalOpenRequest,
            resolvedOpenAction: input.resolvedOpenAction,
            initialCamera: requestedCamera ?? input.initialCamera,
            tileSources: input.tileSources,
            layerGroups: input.layerGroups,
            uiState: input.uiState,
            locationState: locationInteractionState.locationState,
            bearingBoxState: MapBearingBoxState(
                isExpanded: input.bearingBoxState.isExpanded,
                compassHeadingDegrees: input.bearingBoxState.compassHeadingDegrees,
                camera: bearingBoxCamera ?? observedCamera ?? requestedCamera ?? input.initialCamera,
                mapElevationMeters: input.bearingBoxState.mapElevationMeters
            ),
            isActionDockExpanded: input.isActionDockExpanded,
            currentCanvasName: input.currentCanvasName,
            lineTrackingDisplay: input.lineTrackingDisplay,
            isLineTrackingActive: input.isLineTrackingActive,
            isRecordingStarted: input.isRecordingStarted,
            isRecordingPaused: input.isRecordingPaused,
            isFreehandActive: input.isFreehandActive
        )
    }

    private var containerState: MapSceneContainerState {
        MapSceneContainerState(
            input: liveInput,
            selectedOnlineRegionName: selectedOnlineRegion?.name
        )
    }

    private var chromePlacement: MapSceneChromePlacementState {
        MapSceneChromePlacementState(
            input: liveInput,
            containerState: containerState
        )
    }

    private var layerSheetState: MapSceneLayerSheetState {
        MapSceneLayerSheetState(
            input: liveInput,
            selectedOnlineRegion: selectedOnlineRegion,
            layerGroups: liveInput.layerGroups.values.sorted { $0.label.localizedCaseInsensitiveCompare($1.label) == .orderedAscending },
            allowLayering: currentAllowLayering
        )
    }

    private var isShowingLayerSheet: Binding<Bool> {
        Binding(
            get: { layerSheetState.isPresented },
            set: { isPresented in
                onPresentSheet(isPresented ? .layers : nil)
            }
        )
    }

    private var currentCamera: SavedMapCamera {
        observedCamera ?? requestedCamera ?? input.initialCamera
    }

    private var activeRegionBounds: RegionBounds? {
        selectedOnlineRegion?.bounds ?? input.activeRegionBounds
    }

    private var isSelectingOfflineRegion: Bool {
        input.uiState.activityState == .createRegion && input.selectedTarget?.kind == .online
    }

    private var isPresentingOfflineRegionSaveDialog: Bool {
        isSelectingOfflineRegion && offlineRegionSelection.pendingAccept && !offlineRegionSelection.isEmpty
    }

    private var offlineRegionSaveDialogBinding: Binding<Bool> {
        Binding(
            get: { isPresentingOfflineRegionSaveDialog },
            set: { isPresented in
                if !isPresented {
                    dismissOfflineRegionSelection()
                }
            }
        )
    }

    private var offlineRegionSaveDialogState: OfflineRegionSaveDialogState {
        OfflineRegionSaveDialogState(
            selection: offlineRegionSelection.snapshot(),
            startZoom: Int(currentCamera.zoom.rounded()),
            tileSources: input.tileSources,
            layerGroups: input.layerGroups
        )
    }

    var body: some View {
        ZStack {
            MapScreenSurfaceView(
                input: liveInput,
                containerState: containerState,
                mapBridge: offlineRegionMapBridge,
                onStyleLoaded: onStyleLoaded,
                onCameraChanged: handleCameraChanged,
                onCameraIdle: handleCameraIdle,
                onUserLocationChange: handleUserLocationChange,
                onUserLocationFailure: handleUserLocationFailure,
                onGesturePanBegan: handleGesturePanBegan
            )
            .ignoresSafeArea(edges: .all)

            if isSelectingOfflineRegion {
                OfflineRegionMapSelectionOverlay(
                    bridge: offlineRegionMapBridge,
                    selection: $offlineRegionSelection,
                    color: selectionColor,
                    camera: currentCamera
                )
                .ignoresSafeArea(edges: .all)

                OfflineRegionSelectionControlsView(
                    canAccept: !offlineRegionSelection.isEmpty,
                    onAccept: presentOfflineRegionSaveDialog,
                    onCancel: dismissOfflineRegionSelection
                )
                .ignoresSafeArea(edges: .all)
            }

            MapScreenChromeView(
                input: liveInput,
                containerState: containerState,
                chromePlacement: chromePlacement,
                toastMessage: toastMessage,
                onBack: onBack,
                onPresentSheet: onPresentSheet,
                onDownloadRegionTap: beginOfflineRegionSelection,
                onLocationTap: handleLocationButtonTap,
                onToast: showToast
            )
        }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: isShowingLayerSheet) {
            MapSceneLayerSheetView(
                state: layerSheetState,
                onDismiss: { onPresentSheet(nil) },
                onBaseMapSelected: onBaseMapSelected,
                onLayerVisibilityChange: onLayerVisibilityChange,
                onLayerOpacityChange: onLayerOpacityChange,
                onAllowLayeringChange: onAllowLayeringChange
            )
        }
        .sheet(isPresented: offlineRegionSaveDialogBinding) {
            OfflineRegionSaveDialogView(
                state: offlineRegionSaveDialogState,
                onDismiss: dismissOfflineRegionSelection,
                onSave: saveOfflineRegion
            )
        }
        .task {
            configureLocationStateIfNeeded()
            syncOfflineRegionSelectionMode()
        }
        .onDisappear {
            authorizationController.onStatusChange = nil
        }
        .onChange(of: input.selectedTarget) { _, _ in
            resetCameraStateForNewMapInput()
            if !isSelectingOfflineRegion {
                dismissOfflineRegionSelectionIfNeeded()
            }
            syncOfflineRegionSelectionMode()
        }
        .onChange(of: input.regionNavigationNonce) { _, _ in
            resetCameraStateForNewMapInput()
        }
        .onChange(of: input.uiState.activityState) { _, _ in
            if !isSelectingOfflineRegion {
                dismissOfflineRegionSelectionIfNeeded()
            }
            syncOfflineRegionSelectionMode()
        }
    }

    private func configureLocationStateIfNeeded() {
        authorizationController.onStatusChange = { status in
            handleAuthorizationChange(status)
        }
        if observedCamera == nil {
            observedCamera = input.initialCamera
        }
        if bearingBoxCamera == nil {
            bearingBoxCamera = input.initialCamera
        }
        let seededPermission = MapLocationPermissionState(authorizationStatus: authorizationController.authorizationStatus)
        locationInteractionState = locationInteractionState.updatingLocationState(
            locationInteractionState.locationState.updatingPermission(seededPermission)
        )
        apply(
            MapLocationInteractionPolicy.resolveAuthorizationChange(
                state: locationInteractionState,
                permission: seededPermission,
                currentCamera: currentCamera,
                nowUptimeSeconds: ProcessInfo.processInfo.systemUptime,
                activeRegionBounds: activeRegionBounds
            )
        )
    }

    private func resetCameraStateForNewMapInput() {
        observedCamera = input.initialCamera
        requestedCamera = nil
        pendingProgrammaticCamera = nil
        bearingBoxCamera = input.initialCamera
    }

    private func beginOfflineRegionSelection() {
        offlineRegionSelection.clear()
        onActivityStateChange(.createRegion)
        syncOfflineRegionSelectionMode()
    }

    private func presentOfflineRegionSaveDialog() {
        guard !offlineRegionSelection.isEmpty else {
            return
        }
        offlineRegionSelection.normalizeToRectangle()
        offlineRegionSelection.pendingAccept = true
    }

    private func dismissOfflineRegionSelectionIfNeeded() {
        guard !offlineRegionSelection.isEmpty || offlineRegionSelection.pendingAccept else {
            return
        }
        offlineRegionSelection.clear()
    }

    private func dismissOfflineRegionSelection() {
        offlineRegionSelection.clear()
        onActivityStateChange(.default)
        syncOfflineRegionSelectionMode()
    }

    private func syncOfflineRegionSelectionMode() {
        offlineRegionMapBridge.updateSelectionMode(
            isEnabled: isSelectingOfflineRegion,
            selection: $offlineRegionSelection
        )
    }

    private func saveOfflineRegion(_ result: OfflineRegionSaveDialogResult) {
        applyOfflineRegionSaveResult(result)
        let selection = offlineRegionSelection.snapshot()
        let defaultRegionMinimumZoom = resolvedDefaultRegionMinimumZoom

        dismissOfflineRegionSelection()
        Task {
            await onCreateOfflineRegion(selection, defaultRegionMinimumZoom, result.selectedSourceIDs)
        }
    }

    private var resolvedDefaultRegionMinimumZoom: Double {
        selectedOnlineRegion?.bounds.map {
            offlineRegionMapBridge.estimateFirstTileZoom(for: $0)
        } ?? 1.0
    }

    private func applyOfflineRegionSaveResult(_ result: OfflineRegionSaveDialogResult) {
        offlineRegionSelection.userLabel = result.userLabel
        offlineRegionSelection.minZoom = result.minZoom
        offlineRegionSelection.maxZoom = result.maxZoom
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        apply(
            MapLocationInteractionPolicy.resolveAuthorizationChange(
                state: locationInteractionState,
                permission: MapLocationPermissionState(authorizationStatus: status),
                currentCamera: currentCamera,
                nowUptimeSeconds: ProcessInfo.processInfo.systemUptime,
                activeRegionBounds: activeRegionBounds
            )
        )
    }

    private func handleLocationButtonTap() {
        apply(
            MapLocationInteractionPolicy.resolveButtonTap(
                state: locationInteractionState,
                currentCamera: currentCamera,
                nowUptimeSeconds: ProcessInfo.processInfo.systemUptime,
                activeRegionBounds: activeRegionBounds
            )
        )
    }

    private func handleUserLocationChange(_ location: MapCurrentLocation) {
        apply(
            MapLocationInteractionPolicy.resolveLocationUpdate(
                state: locationInteractionState,
                location: location,
                currentCamera: currentCamera,
                nowUptimeSeconds: ProcessInfo.processInfo.systemUptime,
                activeRegionBounds: activeRegionBounds
            )
        )
    }

    private func handleUserLocationFailure() {
        apply(
            MapLocationInteractionPolicy.resolveLocationFailure(
                state: locationInteractionState
            )
        )
    }

    private func handleGesturePanBegan() {
        guard locationInteractionState.locationState.followMode.isTrackingActive else {
            return
        }

        let visibleCamera = observedCamera ?? requestedCamera ?? input.initialCamera
        requestedCamera = visibleCamera
        pendingProgrammaticCamera = nil
        bearingBoxCamera = visibleCamera

        apply(
            MapLocationInteractionPolicy.resolveTrackingReset(
                state: locationInteractionState
            )
        )
    }

    private func handleCameraChanged(_ camera: SavedMapCamera) {
        observedCamera = camera
        bearingBoxCamera = camera
    }

    private func handleCameraIdle(_ camera: SavedMapCamera) {
        observedCamera = camera
        bearingBoxCamera = camera
        requestedCamera = camera

        if let pendingProgrammaticCamera {
            if MapTrackingResetPolicy.isCameraTargetFollowingCamera(camera: camera, targetCamera: pendingProgrammaticCamera) {
                self.pendingProgrammaticCamera = nil
                return
            }
            self.pendingProgrammaticCamera = nil
        }

        guard locationInteractionState.locationState.followMode == .tracking,
              let currentLocation = locationInteractionState.locationState.currentLocation,
              !MapTrackingResetPolicy.isCameraTargetFollowingUser(camera: camera, userLocation: currentLocation) else {
            return
        }

        apply(
            MapLocationInteractionPolicy.resolveTrackingReset(
                state: locationInteractionState
            )
        )
    }

    private func apply(_ result: MapLocationInteractionResult) {
        locationInteractionState = result.state
        if let camera = result.camera {
            requestedCamera = camera
            pendingProgrammaticCamera = camera
            observedCamera = camera
            bearingBoxCamera = camera
        }
        if let toastMessage = result.toastMessage {
            showToast(toastMessage)
        }
        if result.requestsPermission {
            authorizationController.requestWhenInUseAuthorization()
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard toastMessage == message else {
                return
            }
            toastMessage = nil
        }
    }
}

private struct OfflineRegionSelectionControlsView: View {
    let canAccept: Bool
    let onAccept: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack {
            Spacer()
            HStack {
                Spacer()
                VStack(spacing: 8) {
                    Button(action: onAccept) {
                        Image(systemName: "checkmark")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.black)
                            .frame(width: 56, height: 56)
                            .background(Color.green, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canAccept)
                    .opacity(canAccept ? 1 : 0.5)
                    .accessibilityLabel("Accept region selection")

                    Button(action: onCancel) {
                        Image(systemName: "xmark")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(.black)
                            .frame(width: 56, height: 56)
                            .background(Color.red, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel region selection")
                }
                .padding(16)
            }
        }
    }
}

private struct MapScreenSurfaceView: View {
    let input: MapSceneInput
    let containerState: MapSceneContainerState
    let mapBridge: OfflineRegionMapBridge
    let onStyleLoaded: (String?, String?) -> Void
    let onCameraChanged: (SavedMapCamera) -> Void
    let onCameraIdle: (SavedMapCamera) -> Void
    let onUserLocationChange: (MapCurrentLocation) -> Void
    let onUserLocationFailure: () -> Void
    let onGesturePanBegan: () -> Void

    var body: some View {
        ZStack {
            MapSceneRenderSurface(
                state: MapSceneRenderSurfaceState(input: input),
                mapBridge: mapBridge,
                height: nil,
                cornerRadius: 0,
                showsBorder: false,
                showsModeBadge: false,
                onStyleLoaded: onStyleLoaded,
                onCameraChanged: onCameraChanged,
                onCameraIdle: onCameraIdle,
                onUserLocationChange: onUserLocationChange,
                onUserLocationFailure: onUserLocationFailure,
                onGesturePanBegan: onGesturePanBegan
            )

            MapSceneCenterCrosshairView()

            if containerState.showsEmptySelectionState {
                ContentUnavailableView(
                    "Choose a map",
                    systemImage: "map",
                    description: Text("Shell picks region. Scene waits.")
                )
                .padding()
            }
        }
    }
}

private struct MapScreenChromeView: View {
    let input: MapSceneInput
    let containerState: MapSceneContainerState
    let chromePlacement: MapSceneChromePlacementState
    let toastMessage: String?
    let onBack: () -> Void
    let onPresentSheet: (MapSceneSheet?) -> Void
    let onDownloadRegionTap: () -> Void
    let onLocationTap: () -> Void
    let onToast: (String) -> Void

    @State private var isBearingBoxExpanded = false
    @State private var isActionDockExpanded = false
    @State private var isOverlayVisible = true
    @State private var isLineTrackingActive = false
    @State private var lineTrackingDisplay: String?

    private var bearingBoxState: MapBearingBoxPresentationState {
        MapBearingBoxPresentationState(
            input: MapSceneInput(
                selectedTarget: input.selectedTarget,
                regionNavigationNonce: input.regionNavigationNonce,
                baseMapStyles: input.baseMapStyles,
                hasServerConnectionIssue: input.hasServerConnectionIssue,
                onlineRegionOpenEffect: input.onlineRegionOpenEffect,
                offlineRegionOpenEffect: input.offlineRegionOpenEffect,
                routeDisplay: input.routeDisplay,
                pendingLibraryOpenRequest: input.pendingLibraryOpenRequest,
                pendingExternalOpenRequest: input.pendingExternalOpenRequest,
                resolvedOpenAction: input.resolvedOpenAction,
                initialCamera: input.initialCamera,
                tileSources: input.tileSources,
                layerGroups: input.layerGroups,
                uiState: input.uiState,
                locationState: input.locationState,
                bearingBoxState: input.bearingBoxState,
                isActionDockExpanded: input.isActionDockExpanded,
                currentCanvasName: input.currentCanvasName,
                lineTrackingDisplay: lineTrackingDisplay,
                isLineTrackingActive: isLineTrackingActive,
                isRecordingStarted: input.isRecordingStarted,
                isRecordingPaused: input.isRecordingPaused,
                isFreehandActive: input.isFreehandActive
            ),
            isExpandedOverride: isBearingBoxExpanded
        )
    }

    private var actionDockState: MapActionDockPresentationState {
        MapActionDockPresentationState(
            input: input,
            isExpandedOverride: isActionDockExpanded,
            overlayVisibleOverride: isOverlayVisible,
            lineTrackingActiveOverride: isLineTrackingActive
        )
    }

    private var chromeStatusState: MapSceneChromeStatusState {
        MapSceneChromeStatusState(input: input)
    }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                if chromePlacement.showsConnectionBanner {
                    MapScreenConnectionBanner()
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                }

                ZStack(alignment: .top) {
                    HStack(alignment: .top) {
                        if chromeStatusState.showsRecordingChip {
                            MapSceneRecordingStatusChipView(isPaused: chromeStatusState.isRecordingPaused, onTap: {})
                        } else {
                            Spacer()
                                .frame(width: 38, height: 38)
                        }

                        Spacer(minLength: 0)

                        if chromeStatusState.showsFreehandChip {
                            MapSceneFreehandStatusChipView()
                        } else {
                            Spacer()
                                .frame(width: 38, height: 38)
                        }
                    }
                    .padding(.horizontal, 16)

                    if chromePlacement.showsBearingBox {
                        MapSceneBearingBoxView(
                            state: bearingBoxState,
                            onExpandedChange: {
                                isBearingBoxExpanded.toggle()
                            },
                            onToast: onToast
                        )
                        .padding(.horizontal, 8)
                    }
                }
                .padding(.top, chromePlacement.topChromePadding)

                Spacer()
            }

            if containerState.showsVisibleLegend {
                VisibleLegendOverlayView(
                    visibleSourceLegends: resolveVisibleSourceLegends(
                        tileSources: input.tileSources,
                        layerGroups: input.layerGroups
                    )
                )
                .padding(.top, 12)
                .padding(.leading, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            if chromePlacement.showsMapboxLogo {
                MapboxLogoOverlayView()
                    .padding(.leading, 100)
                    .padding(.bottom, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }

            if chromePlacement.showsActionArea {
                MapSceneActionDockView(
                    state: actionDockState,
                    onMenuTap: {
                        isActionDockExpanded.toggle()
                    },
                    onMainMenuTap: onBack,
                    onDownloadRegionTap: onDownloadRegionTap,
                    onLayersTap: {
                        onPresentSheet(.layers)
                    },
                    onOverlayToggle: {
                        isOverlayVisible.toggle()
                    },
                    onStopLineTracking: {
                        isLineTrackingActive = false
                        lineTrackingDisplay = nil
                    },
                    onLocationTap: onLocationTap
                )
                .padding(16)
                .frame(
                    maxWidth: .infinity,
                    maxHeight: .infinity,
                    alignment: chromePlacement.actionDockSide.actionAreaAlignment
                )
            }

            if let toastMessage {
                MapSceneToastView(message: toastMessage)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 28)
                    .transition(.opacity)
            }
        }
        .task {
            isBearingBoxExpanded = input.bearingBoxState.isExpanded
            isActionDockExpanded = input.isActionDockExpanded
            isOverlayVisible = input.uiState.isDrawingCanvasVisible || (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
            isLineTrackingActive = input.isLineTrackingActive
            lineTrackingDisplay = input.lineTrackingDisplay
        }
    }
}

private struct MapScreenConnectionBanner: View {
    var body: some View {
        Text("Server connection issue")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(MapChromeStyle.foreground)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(MapChromeStyle.background, in: Capsule())
    }
}
