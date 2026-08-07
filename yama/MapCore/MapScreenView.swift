import CoreLocation
import MapLibre
import SwiftUI
import UserNotifications

private func makeSavedCanvasManagementActions(
    userID: String,
    syncCoordinator: GeoJSONSyncCoordinator?,
    publishController: CanvasPublishController?
) -> SavedCanvasManagementActions {
    SavedCanvasManagementActions(
        enableSync: { canvas in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.enableSync(userID: userID, regionID: canvas.regionID, canvasID: canvas.id) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        disableSync: { canvas in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.disableSync(userID: userID, regionID: canvas.regionID, canvasID: canvas.id) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        retrySync: { canvas in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.retrySync(userID: userID, regionID: canvas.regionID, canvasID: canvas.id) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        resolveSyncConflict: { canvas, action in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.resolveConflict(userID: userID, regionID: canvas.regionID, canvasID: canvas.id, action: action) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        refreshPublishState: { canvas in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.refreshPublishState(savedCanvas: canvas)
        },
        publish: { canvas, request in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.publishDocument(savedCanvas: canvas, request: request)
        },
        patchPublishMetadata: { canvas, request in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.patchPublishMetadata(savedCanvas: canvas, request: request)
        },
        rebuildPublishedSnapshot: { canvas in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.rebuildPublishedSnapshot(savedCanvas: canvas)
        },
        unpublish: { canvas in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.unpublishDocument(savedCanvas: canvas)
        }
    )
}

func makeSavedCanvasContextKey(_ savedCanvases: [SavedCanvas]) -> String {
    savedCanvases
        .sorted { $0.id < $1.id }
        .map { canvas in
            [
                canvas.id,
                canvas.name,
                canvas.notes,
                String(canvas.updatedAtEpochMilliseconds),
                String(describing: canvas.cloud),
                String(describing: canvas.publish)
            ].joined(separator: "|")
        }
        .joined(separator: "#")
}

struct MapScreenView: View {
    let input: MapSceneInput
    let drawingCanvasSession: DrawingCanvasSessionState
    let savedCanvases: [SavedCanvas]
    let selectedOnlineRegion: NavRegion?
    let currentUserID: String
    let rootAvailableRegion: NavRegion?
    let offlineRegions: [OfflineRegionListItem]
    let currentAllowLayering: Bool
    let entitlements: UserEntitlements
    let selectionColor: Color
    let onBack: () -> Void
    let onPresentSheet: (MapSceneSheet?) -> Void
    let onPresentDialog: (MapSceneDialog?) -> Void
    let onBaseMapSelected: (MapStyle) -> Void
    let onLayerVisibilityChange: (String, Bool) -> Void
    let onLayerOpacityChange: (String, Double) -> Void
    let onAllowLayeringChange: (Bool) -> Void
    let onLockedLayerTap: (LayerGroup) -> Void
    let onActivityStateChange: (MapActivityState) -> Void
    let onBeginDrawing: () -> Void
    let onRequestCloseDrawing: (@escaping @MainActor @Sendable () -> Void) -> Void
    let onConfirmPendingCanvasClose: () -> Void
    let onDismissPendingCanvasClose: () -> Void
    let onHidePendingCanvasCloseDialog: () -> Void
    let onSetDrawingCanvasVisible: (Bool) -> Void
    let onSetDisplayedRouteVisible: (Bool) -> Void
    let onLoadSavedCanvas: (SavedCanvas) -> Void
    let onDeleteSavedCanvas: (SavedCanvas) async throws -> Void
    let onSaveActiveCanvas: (_ name: String, _ notes: String?, _ overwriteCanvasID: String?) async throws -> SavedCanvas?
    let onApplyDraftCanvasInfo: (_ title: String, _ notes: String) -> Void
    let onUpdateSavedCanvasInfo: (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas
    let onManagedSavedCanvas: (SavedCanvas) -> Void
    let geoJSONSyncCoordinator: GeoJSONSyncCoordinator?
    let canvasPublishController: CanvasPublishController?
    let planRegionResolver: PlanRegionResolver
    let onImportGeoJSONCanvas: (ImportedCanvasPayload) throws -> SavedCanvas
    let pendingExternalFileOpenRequest: ExternalFileOpenRequest?
    let onConsumePendingExternalFileOpenRequest: (String) -> Void
    let onCreateOfflineRegion: (OfflineRegionSelection, Double, [String]) async -> Void
    let onOpenOnlineRegion: (NavRegion) -> Void
    let onOpenOfflineRegion: (OfflineRegionListItem) -> Void
    let onOpenRegionByID: (String) -> RegionOpenByIDResult
    let onShowRoute: (RouteDisplayPayload) -> Void
    let onClearDisplayedRoute: () -> Void
    let onQueuePendingRouteDisplay: (PendingRouteDisplayRequest) -> Void
    let onConsumeResolvedOpenAction: () -> Void
    let onStyleLoaded: (String?, String?) -> Void

    @Environment(\.scenePhase) private var scenePhase

    private let recordingRepository = RecordingGPXRepository()
    private let canvasRepository = CanvasRepository()

    @State private var recordingRuntime = RecordingRuntime.shared
    @State private var authorizationController = MapLocationAuthorizationController()
    @State private var compassController = MapCompassController()
    @State private var locationInteractionState = MapLocationInteractionState()
    @State private var compassHeadingDegrees = 0.0
    @State private var observedCamera: SavedMapCamera?
    @State private var requestedCamera: SavedMapCamera?
    @State private var pendingProgrammaticCamera: SavedMapCamera?
    @State private var bearingBoxCamera: SavedMapCamera?
    @State private var geometryCameraRequest: MapSceneGeometryCameraRequest?
    @State private var nextGeometryCameraRequestToken = 1
    @State private var toastMessage: String?
    @State private var offlineRegionSelection = OfflineRegionSelectionDraft()
    @State private var offlineRegionMapBridge = OfflineRegionMapBridge()
    @State private var drawingMapBridge = DrawingMapBridge()
    @State private var recordingPermissionPipeline = RecordingPermissionPipeline()
    @State private var savedRecordings: [SavedRouteRecording] = []
    @State private var displayedSavedRecording: DisplayedSavedRecording?
    @State private var recordingInfoEditor: RecordingInfoEditorSession?
    @State private var recordingInfoStatsState: RecordingInfoStatsState = .unloaded
    @State private var recordingInfoTitle = ""
    @State private var recordingInfoNotes = ""
    @State private var routeFileName = ""
    @State private var isPresentingSaveRouteDialog = false
    @State private var isPresentingRecordingCancelDialog = false
    @State private var isPresentingRecordingInfoDismissChanges = false
    @State private var isPresentingRecordingImport = false
    @State private var isPresentingCanvasCloseSaveDialog = false
    @State private var canvasCloseSaveName = ""
    @State private var recordingExportDocument: ExportedRecordingDocument?
    @State private var canvasCoordinator: MapScreenCanvasCoordinator
    @State private var savedRouteSelectionRequestToken = 0
    @State private var recordingClockTick = 0
    @State private var drawingOverlayCameraVersion = 0
    @State private var isBearingBoxExpanded = false
    @State private var mapCrosshairElevationMeters: Double?
    @State private var demQueryService = MapLibreMapViewDEMQueryService()
    @State private var demMapViewIdentity: ObjectIdentifier?
    @State private var demMapViewGeneration = 0
    @State private var loadedDEMMapViewGeneration: Int?
    @State private var loadedDEMStyleURLString: String?
    @State private var demStyleLoadGeneration = 0

    init(
        input: MapSceneInput,
        drawingCanvasSession: DrawingCanvasSessionState,
        savedCanvases: [SavedCanvas],
        selectedOnlineRegion: NavRegion?,
        currentUserID: String,
        rootAvailableRegion: NavRegion?,
        offlineRegions: [OfflineRegionListItem],
        currentAllowLayering: Bool,
        entitlements: UserEntitlements,
        selectionColor: Color,
        onBack: @escaping () -> Void,
        onPresentSheet: @escaping (MapSceneSheet?) -> Void,
        onPresentDialog: @escaping (MapSceneDialog?) -> Void,
        onBaseMapSelected: @escaping (MapStyle) -> Void,
        onLayerVisibilityChange: @escaping (String, Bool) -> Void,
        onLayerOpacityChange: @escaping (String, Double) -> Void,
        onAllowLayeringChange: @escaping (Bool) -> Void,
        onLockedLayerTap: @escaping (LayerGroup) -> Void,
        onActivityStateChange: @escaping (MapActivityState) -> Void,
        onBeginDrawing: @escaping () -> Void,
        onRequestCloseDrawing: @escaping (@escaping @MainActor @Sendable () -> Void) -> Void,
        onConfirmPendingCanvasClose: @escaping () -> Void,
        onDismissPendingCanvasClose: @escaping () -> Void,
        onHidePendingCanvasCloseDialog: @escaping () -> Void,
        onSetDrawingCanvasVisible: @escaping (Bool) -> Void,
        onSetDisplayedRouteVisible: @escaping (Bool) -> Void,
        onLoadSavedCanvas: @escaping (SavedCanvas) -> Void,
        onDeleteSavedCanvas: @escaping (SavedCanvas) async throws -> Void,
        onSaveActiveCanvas: @escaping (_ name: String, _ notes: String?, _ overwriteCanvasID: String?) async throws -> SavedCanvas?,
        onApplyDraftCanvasInfo: @escaping (_ title: String, _ notes: String) -> Void,
        onUpdateSavedCanvasInfo: @escaping (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas,
        onManagedSavedCanvas: @escaping (SavedCanvas) -> Void,
        geoJSONSyncCoordinator: GeoJSONSyncCoordinator?,
        canvasPublishController: CanvasPublishController?,
        planRegionResolver: PlanRegionResolver,
        onImportGeoJSONCanvas: @escaping (ImportedCanvasPayload) throws -> SavedCanvas,
        pendingExternalFileOpenRequest: ExternalFileOpenRequest? = nil,
        onConsumePendingExternalFileOpenRequest: @escaping (String) -> Void = { _ in },
        onCreateOfflineRegion: @escaping (OfflineRegionSelection, Double, [String]) async -> Void,
        onOpenOnlineRegion: @escaping (NavRegion) -> Void,
        onOpenOfflineRegion: @escaping (OfflineRegionListItem) -> Void,
        onOpenRegionByID: @escaping (String) -> RegionOpenByIDResult,
        onShowRoute: @escaping (RouteDisplayPayload) -> Void,
        onClearDisplayedRoute: @escaping () -> Void,
        onQueuePendingRouteDisplay: @escaping (PendingRouteDisplayRequest) -> Void,
        onConsumeResolvedOpenAction: @escaping () -> Void,
        onStyleLoaded: @escaping (String?, String?) -> Void
    ) {
        self.input = input
        self.drawingCanvasSession = drawingCanvasSession
        self.savedCanvases = savedCanvases
        self.selectedOnlineRegion = selectedOnlineRegion
        self.currentUserID = currentUserID
        self.rootAvailableRegion = rootAvailableRegion
        self.offlineRegions = offlineRegions
        self.currentAllowLayering = currentAllowLayering
        self.entitlements = entitlements
        self.selectionColor = selectionColor
        self.onBack = onBack
        self.onPresentSheet = onPresentSheet
        self.onPresentDialog = onPresentDialog
        self.onBaseMapSelected = onBaseMapSelected
        self.onLayerVisibilityChange = onLayerVisibilityChange
        self.onLayerOpacityChange = onLayerOpacityChange
        self.onAllowLayeringChange = onAllowLayeringChange
        self.onLockedLayerTap = onLockedLayerTap
        self.onActivityStateChange = onActivityStateChange
        self.onBeginDrawing = onBeginDrawing
        self.onRequestCloseDrawing = onRequestCloseDrawing
        self.onConfirmPendingCanvasClose = onConfirmPendingCanvasClose
        self.onDismissPendingCanvasClose = onDismissPendingCanvasClose
        self.onHidePendingCanvasCloseDialog = onHidePendingCanvasCloseDialog
        self.onSetDrawingCanvasVisible = onSetDrawingCanvasVisible
        self.onSetDisplayedRouteVisible = onSetDisplayedRouteVisible
        self.onLoadSavedCanvas = onLoadSavedCanvas
        self.onDeleteSavedCanvas = onDeleteSavedCanvas
        self.onSaveActiveCanvas = onSaveActiveCanvas
        self.onApplyDraftCanvasInfo = onApplyDraftCanvasInfo
        self.onUpdateSavedCanvasInfo = onUpdateSavedCanvasInfo
        self.onManagedSavedCanvas = onManagedSavedCanvas
        self.geoJSONSyncCoordinator = geoJSONSyncCoordinator
        self.canvasPublishController = canvasPublishController
        self.planRegionResolver = planRegionResolver
        self.onImportGeoJSONCanvas = onImportGeoJSONCanvas
        self.pendingExternalFileOpenRequest = pendingExternalFileOpenRequest
        self.onConsumePendingExternalFileOpenRequest = onConsumePendingExternalFileOpenRequest
        self.onCreateOfflineRegion = onCreateOfflineRegion
        self.onOpenOnlineRegion = onOpenOnlineRegion
        self.onOpenOfflineRegion = onOpenOfflineRegion
        self.onOpenRegionByID = onOpenRegionByID
        self.onShowRoute = onShowRoute
        self.onClearDisplayedRoute = onClearDisplayedRoute
        self.onQueuePendingRouteDisplay = onQueuePendingRouteDisplay
        self.onConsumeResolvedOpenAction = onConsumeResolvedOpenAction
        self.onStyleLoaded = onStyleLoaded
        _canvasCoordinator = State(initialValue: MapScreenCanvasCoordinator(
            dependencies: .init(
                drawingCanvasSession: drawingCanvasSession,
                recordingRepository: RecordingGPXRepository(),
                onBeginDrawing: onBeginDrawing,
                onRequestCloseDrawing: onRequestCloseDrawing,
                onLoadSavedCanvas: onLoadSavedCanvas,
                onDeleteSavedCanvas: onDeleteSavedCanvas,
                onSaveActiveCanvas: onSaveActiveCanvas,
                onApplyDraftCanvasInfo: onApplyDraftCanvasInfo,
                onUpdateSavedCanvasInfo: onUpdateSavedCanvasInfo,
                onManagedSavedCanvas: onManagedSavedCanvas,
                managementActions: makeSavedCanvasManagementActions(
                    userID: currentUserID,
                    syncCoordinator: geoJSONSyncCoordinator,
                    publishController: canvasPublishController
                ),
                planRegionResolver: planRegionResolver,
                onImportGeoJSONCanvas: onImportGeoJSONCanvas,
                onOpenRegionByID: onOpenRegionByID,
                onClearDisplayedRoute: onClearDisplayedRoute,
                onActivityStateChange: onActivityStateChange
            )
        ))
    }

    private var recordingSession: RecordingSessionStore {
        recordingRuntime.session
    }

    private var recordingEntryService: RecordingEntryService {
        recordingRuntime.entryService
    }

    private var recordingCaptureController: RecordingCaptureController {
        recordingRuntime.captureController
    }

    private var recordingSnapshot: RecordingSessionSnapshot {
        recordingSession.snapshot
    }

    private var recordedDurationMilliseconds: Int64? {
        guard recordingSnapshot.hasDraft else {
            return nil
        }
        return recordingSession.recordedDurationMilliseconds(
            nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds()
        )
    }

    private var recordingStats: RecordedRouteStats? {
        guard !recordingSnapshot.points.isEmpty,
              let recordedDurationMilliseconds else {
            return nil
        }
        return calculateRecordedRouteStats(
            points: recordingSnapshot.points,
            recordedDurationMilliseconds: recordedDurationMilliseconds
        )
    }

    private var recordingRegionID: String? {
        resolveRecordingRegionID(
            onlineRegion: selectedOnlineRegion,
            offlineMetadata: input.offlineRegionOpenEffect?.metadata,
            activeRegionID: selectedOnlineRegion?.id ?? input.selectedTarget?.canonicalRegionID,
            selectedTarget: input.selectedTarget
        )
    }

    private var recordingRegionLabel: String? {
        resolveRecordingPickerRegionLabel(
            onlineRegion: selectedOnlineRegion,
            activeRegionName: input.activeRegionName,
            activeRegionID: recordingRegionID,
            offlineMetadata: input.offlineRegionOpenEffect?.metadata,
            selectedTarget: input.selectedTarget
        )
    }

    private var currentRecordingRegionMetadata: RecordingRegionMetadata? {
        resolveCurrentRecordingRegionMetadata(
            onlineRegion: selectedOnlineRegion,
            offlineMetadata: input.offlineRegionOpenEffect?.metadata,
            activeRegionID: recordingRegionID,
            activeRegionName: input.activeRegionName,
            selectedTarget: input.selectedTarget,
            currentMapOpenKey: MapOpenKey(target: input.selectedTarget),
            activeRegionBounds: activeRegionBounds
        )
    }

    private var recordingSelectionState: SavedRouteDisplaySelectionState {
        resolveRecordingSelectionState(
            input: liveInput,
            offlineRegions: offlineRegions.filter(\.isVisibleToUser)
        )
    }

    private var liveUIState: MapSceneUIState {
        MapSceneUIState(
            activityState: input.uiState.activityState,
            actionDockSide: input.uiState.actionDockSide,
            activeSheet: input.uiState.activeSheet,
            activeDialog: input.uiState.activeDialog,
            canvasPicker: input.uiState.canvasPicker,
            recordingPicker: input.uiState.recordingPicker,
            editor: input.uiState.editor,
            selectedPOIDistanceDisplay: canvasCoordinator.trackingState.selectedPoiDistanceDisplay,
            isDrawingCanvasVisible: input.uiState.isDrawingCanvasVisible,
            isDisplayedRouteVisible: input.uiState.isDisplayedRouteVisible
        )
    }

    private var isShowingCollabPlanDialog: Binding<Bool> {
        Binding(
            get: { input.uiState.activeDialog == .collaborationPlan },
            set: { isPresented in
                self.onPresentDialog(isPresented ? .collaborationPlan : nil)
            }
        )
    }

    private var isShowingUnsavedCanvasChangesDialog: Binding<Bool> {
        Binding(
            get: { input.uiState.activeDialog == .unsavedCanvasChanges },
            set: { isPresented in
                guard !isPresented else {
                    return
                }
                onDismissPendingCanvasClose()
            }
        )
    }

    private var liveInput: MapSceneInput {
        input.copy(
            initialCamera: requestedCamera ?? input.initialCamera,
            uiState: liveUIState,
            locationState: locationInteractionState.locationState,
            bearingBoxState: MapBearingBoxState(
                isExpanded: isBearingBoxExpanded,
                compassHeadingDegrees: compassHeadingDegrees,
                camera: bearingBoxCamera ?? observedCamera ?? requestedCamera ?? input.initialCamera,
                mapElevationMeters: mapCrosshairElevationMeters
            ),
            isActionDockExpanded: input.isActionDockExpanded,
            currentCanvasName: .some(drawingCanvasSession.currentCanvasName),
            lineTrackingDisplay: .some(canvasCoordinator.lineTrackingDisplay()),
            isLineTrackingActive: canvasCoordinator.isLineTrackingActive(),
            isRecordingStarted: shouldShowRecordingStatusIndicator(recordingSnapshot),
            isRecordingPaused: recordingSnapshot.status == .paused && recordingSnapshot.hasStartedRecording,
            isFreehandActive: drawingCanvasState.isFreehandContinuationActive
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
            entitlements: entitlements,
            layerGroups: liveInput.orderedLayerGroups,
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

    private func requestGeometryCamera(target: MapSceneGeometryCameraTarget?) {
        guard let target else {
            return
        }
        geometryCameraRequest = MapSceneGeometryCameraRequest(
            requestToken: nextGeometryCameraRequestToken,
            target: target
        )
        nextGeometryCameraRequestToken += 1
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

    private var isShowingRecordingPicker: Binding<Bool> {
        Binding(
            get: { input.uiState.activeSheet == .recordingPicker },
            set: { isPresented in
                onPresentSheet(isPresented ? .recordingPicker : nil)
            }
        )
    }

    private var isShowingSaveRouteDialog: Binding<Bool> {
        Binding(
            get: { isPresentingSaveRouteDialog },
            set: { isPresentingSaveRouteDialog = $0 }
        )
    }

    private var isShowingRecordingImportPicker: Binding<Bool> {
        Binding(
            get: { isPresentingRecordingImport },
            set: { isPresentingRecordingImport = $0 }
        )
    }

    private var currentRecordingSelectionContextKey: String {
        "\(input.selectedTarget?.concreteTargetID ?? "none")#\(input.regionNavigationNonce)"
    }

    private var canvasContextSyncKey: String {
        [
            input.selectedTarget?.canonicalRegionID ?? "none",
            input.activeRegionName ?? "none",
            recordingRegionID ?? "none",
            makeSavedCanvasContextKey(savedCanvases),
            String(savedRecordings.count),
            savedRecordings.map(\.id).sorted().joined(separator: ","),
            displayedSavedRecording?.recording.id ?? "none"
        ].joined(separator: "#")
    }

    private var drawingCanvasState: DrawingCanvasState {
        drawingCanvasSession.canvasState
    }

    private var canvasContext: MapScreenCanvasCoordinator.Context {
        .init(
            selectedTargetRegionID: input.selectedTarget?.canonicalRegionID,
            activeRegionName: input.activeRegionName,
            savedCanvases: savedCanvases,
            savedRecordings: savedRecordings,
            displayedSavedRecording: displayedSavedRecording,
            recordingRegionID: recordingRegionID
        )
    }

    private var lineTrackingEffectKey: LineTrackingEffectKey {
        canvasCoordinator.lineTrackingEffectKey(
            currentLocation: locationInteractionState.locationState.currentLocation
        )
    }

    private var preferredRasterDEMSourceIDs: [String] {
        input.offlineRegionOpenEffect?.definition?.selectedSourceIDs
            ?? input.offlineRegionOpenEffect?.metadata.selectedSourceIDs
            ?? []
    }

    private var rasterDEMSourceID: String? {
        resolvePreferredRasterDEMSourceID(
            tileSources: input.tileSources,
            layerGroups: input.layerGroups,
            preferredSourceIDs: preferredRasterDEMSourceIDs
        )
    }

    private var isDEMQueryReady: Bool {
        guard let activeStyleURLString = normalizeMapDEMStyleURLString(liveInput.activeStyleURLString) else {
            return false
        }
        return demQueryService.mapView != nil
            && loadedDEMStyleURLString == activeStyleURLString
            && loadedDEMMapViewGeneration == demMapViewGeneration
    }

    private var demQueryContextKey: CanvasDEMQueryContextKey {
        CanvasDEMQueryContextKey(
            isMapReady: isDEMQueryReady,
            rasterDEMSourceID: rasterDEMSourceID,
            styleURLString: liveInput.activeStyleURLString,
            styleLoadGeneration: demStyleLoadGeneration
        )
    }

    var body: some View {
        ZStack {
            MapScreenSurfaceView(
                input: liveInput,
                containerState: containerState,
                mapBridge: offlineRegionMapBridge,
                drawingBridge: drawingMapBridge,
                drawingCanvasState: drawingCanvasState,
                trackedLineDrawingID: canvasCoordinator.trackedLineDrawingID(),
                drawingOverlayCameraVersion: drawingOverlayCameraVersion,
                displayedRoutePoints: input.uiState.isDisplayedRouteVisible ? (displayedSavedRecording?.points ?? []) : [],
                activeRecordingPoints: input.uiState.activityState == .record ? recordingSnapshot.points : [],
                geometryCameraRequest: geometryCameraRequest,
                onStyleLoaded: handleStyleLoaded,
                onMapViewReady: handleMapViewReady,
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
                recordingSnapshot: recordingSnapshot,
                drawingCanvasState: drawingCanvasState,
                selectedPoiDistanceDisplay: canvasCoordinator.trackingState.selectedPoiDistanceDisplay,
                trackedLineTarget: canvasCoordinator.trackingState.trackedLineTarget,
                displayedSavedRecording: displayedSavedRecording,
                recordedDurationMilliseconds: recordedDurationMilliseconds,
                recordingStats: recordingStats,
                toastMessage: toastMessage,
                isBearingBoxExpanded: isBearingBoxExpanded,
                onBack: onBack,
                onPresentDialog: onPresentDialog,
                onPresentSheet: onPresentSheet,
                onDownloadRegionTap: beginOfflineRegionSelection,
                onBearingBoxExpandedChange: handleBearingBoxExpandedChange,
                onLocationTap: handleLocationButtonTap,
                onPlanTap: onBeginDrawing,
                onRecordTap: handleRecordTap,
                onRecordingsTap: { onPresentSheet(.recordingPicker) },
                onRecordingStatusTap: handleRecordingStatusChipTap,
                onStartOrResumeRecording: handleStartOrResumeRecording,
                onPauseRecording: { recordingCaptureController.pause() },
                onCancelRecording: handleCancelRecording,
                onSaveRecording: handleSaveRecordingTap,
                onCloseRecording: handleCloseRecording,
                onSetDrawingCanvasVisible: onSetDrawingCanvasVisible,
                onSetDisplayedRouteVisible: onSetDisplayedRouteVisible,
                onOpenCanvasPicker: canvasCoordinator.openCanvasPicker,
                onOpenCanvasInfo: canvasCoordinator.openCanvasInfoEditor,
                onOpenCanvasInfoFromMap: canvasCoordinator.openCanvasInfoFromMap,
                onSaveCanvas: canvasCoordinator.openCanvasSaveDialog,
                onExportCanvas: canvasCoordinator.openCanvasExport,
                onUndoCanvas: { drawingCanvasState.undo() },
                onRedoCanvas: { drawingCanvasState.redo() },
                onClearCanvas: { drawingCanvasState.clear() },
                onCancelActiveShape: { drawingCanvasState.cancelActiveStroke() },
                onCompleteActiveShape: { drawingCanvasState.finishStroke() },
                onDeselectSelectedDrawing: { drawingCanvasState.clearSelectionState() },
                onEditSelectedDrawingTitle: {
                    canvasCoordinator.openSelectedDrawingStats(
                        selectedDrawing: canvasCoordinator.selectedDrawing(),
                        isEditable: true,
                        focusTitleOnOpen: true
                    )
                },
                onShowSelectedDrawingStats: {
                    canvasCoordinator.openSelectedDrawingStats(
                        selectedDrawing: canvasCoordinator.selectedDrawing(),
                        isEditable: input.uiState.activityState == .draw
                    )
                },
                onTrackSelectedDrawing: { canvasCoordinator.startSelectedDrawingLineTracking(selectedDrawing: canvasCoordinator.selectedDrawing()) },
                onCloseDrawing: canvasCoordinator.closeDrawingTools,
                onSavedRouteInfoTap: {
                    guard let displayedSavedRecording else {
                        return
                    }
                    openRecordingInfoEditor(displayedSavedRecording.recording)
                },
                onTrackSavedRouteTap: canvasCoordinator.startDisplayedSavedRouteTracking,
                onCloseSavedRouteTap: {
                    displayedSavedRecording = nil
                    onClearDisplayedRoute()
                    canvasCoordinator.stopLineTracking()
                },
                onStopLineTracking: canvasCoordinator.stopLineTracking,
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
                onAllowLayeringChange: onAllowLayeringChange,
                onLockedLayerTap: onLockedLayerTap
            )
        }
        .sheet(isPresented: offlineRegionSaveDialogBinding) {
            OfflineRegionSaveDialogView(
                state: offlineRegionSaveDialogState,
                onDismiss: dismissOfflineRegionSelection,
                onSave: saveOfflineRegion
            )
        }
        .sheet(isPresented: isShowingRecordingPicker) {
            RecordingPickerSheetView(
                recordings: savedRecordings,
                regionName: recordingRegionLabel,
                onDismiss: { onPresentSheet(nil) },
                onImport: { isPresentingRecordingImport = true },
                onOpen: { handleRecordingSelection($0, startTrackingOnDisplay: false) },
                onTrack: { handleRecordingSelection($0, startTrackingOnDisplay: true) },
                onExport: {
                    do {
                        recordingExportDocument = try buildRecordingExportDocument(
                            $0,
                            repository: recordingRepository
                        )
                    } catch {
                        showToast("GPX export failed")
                    }
                },
                onInfo: openRecordingInfoEditor,
                onDelete: handleRecordingDelete
            )
        }
        .sheet(isPresented: isShowingSaveRouteDialog) {
            RecordingSaveDialogView(
                fileName: $routeFileName,
                onDismiss: { isPresentingSaveRouteDialog = false },
                onConfirm: confirmSaveRecording
            )
        }
        .sheet(item: $recordingExportDocument) { exportDocument in
            RecordingExportDocumentPicker(
                sourceURL: exportDocument.fileURL,
                onComplete: {
                    cleanupRecordingExportDocument(exportDocument)
                    showToast("Exported \(exportDocument.fileName)")
                },
                onCancel: { cleanupRecordingExportDocument(exportDocument) }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $isPresentingCanvasCloseSaveDialog) {
            CanvasSaveDialogView(
                canvasName: $canvasCloseSaveName,
                onDismiss: dismissCanvasCloseSaveDialog,
                onConfirm: confirmCanvasCloseSaveDialog
            )
            .presentationDetents([.height(220)])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: isShowingRecordingImportPicker) {
            RecordingImportDocumentPicker(
                onPick: importRecording,
                onCancel: { isPresentingRecordingImport = false }
            )
            .ignoresSafeArea()
        }
        .sheet(item: $recordingInfoEditor) { editor in
            RecordingInfoEditorView(
                confirmLabel: recordingInfoConfirmLabel(
                    editor: editor,
                    title: recordingInfoTitle,
                    notes: recordingInfoNotes
                ),
                requiresNonBlankTitle: true,
                title: $recordingInfoTitle,
                notes: $recordingInfoNotes,
                statsState: recordingInfoStatsState,
                hasChanges: hasRecordingInfoChanges(
                    editor: recordingInfoEditor,
                    title: recordingInfoTitle,
                    notes: recordingInfoNotes
                ),
                onLoadStats: loadRecordingInfoStats,
                onDismiss: requestRecordingInfoDismiss,
                onConfirm: confirmRecordingInfo
            )
        }
        .alert("Discard recording?", isPresented: $isPresentingRecordingCancelDialog) {
            Button("Keep", role: .cancel) {}
            Button("Discard", role: .destructive) {
                applyRecordingExit(.discard)
            }
        } message: {
            Text("Discard this recording draft?")
        }
        .alert("Save changes?", isPresented: $isPresentingRecordingInfoDismissChanges) {
            Button("Cancel", role: .cancel) {}
            Button("Discard", role: .destructive) {
                dismissRecordingInfoEditor()
            }
            Button("Save") {
                confirmRecordingInfo()
            }
            .disabled(!canConfirmRecordingInfo(editor: recordingInfoEditor, title: recordingInfoTitle))
        } message: {
            Text("Activity info has unsaved changes. Save before closing?")
        }
        .alert("Save canvas changes?", isPresented: isShowingUnsavedCanvasChangesDialog) {
            Button("Cancel", role: .cancel) {
                onDismissPendingCanvasClose()
            }
            Button("Discard", role: .destructive) {
                onConfirmPendingCanvasClose()
            }
            Button("Save") {
                handleConfirmUnsavedCanvasSave()
            }
        } message: {
            Text("Current draft has unsaved changes. Save before closing it?")
        }
        .alert("Collab Planning", isPresented: isShowingCollabPlanDialog) {
            Button("Close") {
                self.onPresentDialog(nil)
            }
        } message: {
            Text("This feature is coming soon!\n\nPlan together with real-time collaborative editing.\n\nIf you're excited to try this, send some feedback in the settings page.")
        }
        .mapScreenCanvasPresentations(
            coordinator: canvasCoordinator,
            actionDockSide: input.uiState.actionDockSide
        )
        .mapScreenCanvasEffects(
            coordinator: canvasCoordinator,
            selectedDrawing: canvasCoordinator.selectedDrawing(),
            drawingStatsDrawing: canvasCoordinator.trackingState.drawingStatsSheetState?.drawing,
            currentLocation: locationInteractionState.locationState.currentLocation,
            lineTrackingEffectKey: lineTrackingEffectKey,
            selectedTarget: input.selectedTarget,
            regionNavigationNonce: input.regionNavigationNonce,
            activityState: input.uiState.activityState,
            demQueryContextKey: demQueryContextKey,
            queryElevationMeters: { point in
                queryDEMElevation(at: point)
            },
            loadFallbackLastKnownLocation: { [recordingRuntime] in
                let lastKnownLocation = try? await recordingRuntime.locationProvider.lastKnownLocation()
                return lastKnownLocation.map { PoiDistanceLocationFix($0) }
            }
        )
        .task {
            isBearingBoxExpanded = input.bearingBoxState.isExpanded
            canvasCoordinator.onShowToast = showToast
            canvasCoordinator.onShowFollowupToast = showFollowupToast
            canvasCoordinator.onRequestGeometryCameraForDrawings = { drawings in
                requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: drawings))
            }
            canvasCoordinator.updateContext(canvasContext)
            configureLocationStateIfNeeded()
            syncOfflineRegionSelectionMode()
            syncDrawingMapInteraction()
            refreshRecordingPresentation()
            await handleResolvedOpenActionIfNeeded()
        }
        .task(id: liveInput.activeStyleURLString) {
            handleDEMStyleRequestChange()
        }
        .task(id: demQueryContextKey) {
            refreshBearingBoxElevation()
        }
        .task(id: recordingSnapshot.status) {
            guard recordingSnapshot.status == .recording else {
                return
            }
            while recordingSession.currentSnapshot().status == .recording {
                try? await Task.sleep(for: .seconds(1))
                recordingClockTick += 1
            }
        }
        .task(id: input.routeDisplay.displayedRoute) {
            let syncAction = syncDisplayedSavedRecordingWithRouteDisplay()
            if case .load = syncAction, let displayedSavedRecording {
                requestGeometryCamera(target: resolveRecordedRouteGeometryCameraTarget(routePoints: displayedSavedRecording.points))
            }
            syncRecordingInfoEditorRestoration()
        }
        .task(id: canvasContextSyncKey) {
            canvasCoordinator.onRequestGeometryCameraForDrawings = { drawings in
                requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: drawings))
            }
            canvasCoordinator.updateContext(canvasContext)
        }
        .task(id: input.resolvedOpenAction) {
            await handleResolvedOpenActionIfNeeded()
        }
        .task(id: pendingExternalFileOpenRequest?.requestToken) {
            await handlePendingExternalFileOpenRequestIfNeeded()
        }
        .onDisappear {
            authorizationController.onStatusChange = nil
            compassController.onHeadingChange = nil
            compassController.onAvailabilityChange = nil
            compassController.stopUpdatingHeading()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                syncCompassUpdates()
                syncDisplayedSavedRecordingWithRouteDisplay()
                syncRecordingInfoEditorRestoration()
            } else {
                compassController.stopUpdatingHeading()
            }
        }
        .onChange(of: input.selectedTarget) { _, _ in
            resetCameraStateForNewMapInput()
            if !isSelectingOfflineRegion {
                dismissOfflineRegionSelectionIfNeeded()
            }
            syncOfflineRegionSelectionMode()
            syncDrawingMapInteraction()
            refreshRecordingPresentation()
        }
        .onChange(of: input.regionNavigationNonce) { _, _ in
            resetCameraStateForNewMapInput()
            syncDrawingMapInteraction()
            refreshRecordingPresentation()
        }
        .onChange(of: input.uiState.activityState) { _, _ in
            if !isSelectingOfflineRegion {
                dismissOfflineRegionSelectionIfNeeded()
            }
            syncOfflineRegionSelectionMode()
            syncDrawingMapInteraction()
        }
    }

    private func configureLocationStateIfNeeded() {
        authorizationController.onStatusChange = { status in
            handleAuthorizationChange(status)
        }
        compassController.onHeadingChange = { heading in
            compassHeadingDegrees = heading
        }
        compassController.onAvailabilityChange = { isAvailable in
            if !isAvailable {
                compassHeadingDegrees = 0
            }
        }
        if observedCamera == nil {
            observedCamera = input.initialCamera
        }
        if bearingBoxCamera == nil {
            bearingBoxCamera = input.initialCamera
        }
        let seededPermission = MapLocationPermissionState(authorizationStatus: authorizationController.authorizationStatus)
        syncRecordingLocationContext(hasLocationPermission: seededPermission.isAuthorized)
        syncCompassUpdates(for: seededPermission)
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
        geometryCameraRequest = nil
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

    private func refreshSavedRecordings() {
        guard let recordingRegionID else {
            savedRecordings = []
            return
        }
        savedRecordings = recordingRepository.listSavedRecordings(
            userID: currentUserID,
            regionID: recordingRegionID
        )
    }

    private func refreshRecordingPresentation() {
        refreshSavedRecordings()
        syncDisplayedSavedRecordingWithRouteDisplay()
        syncRecordingInfoEditorRestoration()
    }

    @discardableResult
    private func syncDisplayedSavedRecordingWithRouteDisplay() -> DisplayedSavedRecordingSyncAction {
        let action = resolveDisplayedSavedRecordingSyncAction(
            routeDisplay: input.routeDisplay.displayedRoute,
            currentDisplayedSavedRecording: displayedSavedRecording
        )
        switch action {
        case .clear:
            displayedSavedRecording = nil
        case .keepCurrent:
            break
        case let .updateCurrent(payload):
            if let displayedSavedRecording {
                self.displayedSavedRecording = updateDisplayedSavedRecording(
                    displayedSavedRecording,
                    payload: payload
                )
            }
        case let .load(payload):
            displayedSavedRecording = loadDisplayedSavedRecording(
                repository: recordingRepository,
                userID: currentUserID,
                routeDisplay: payload,
                regionScopedRecordings: savedRecordings
            )
        }
        return action
    }

    private func handleResolvedOpenActionIfNeeded() async {
        if let resolvedCanvas = resolveCanvasResolvedMapOpenAction(input.resolvedOpenAction) {
            guard let savedCanvas = savedCanvases.first(where: { $0.id == resolvedCanvas.canvasID })
                ?? (try? canvasRepository.loadAllCanvases(userID: currentUserID).first(where: { $0.id == resolvedCanvas.canvasID })) else {
                onConsumeResolvedOpenAction()
                return
            }

            requestSavedCanvasOpenWithCloseCheck(
                regionID: input.selectedTarget?.canonicalRegionID,
                currentCanvasSourceID: drawingCanvasSession.currentCanvasSourceID,
                savedCanvas: savedCanvas,
                requestCanvasCloseIfDirty: onRequestCloseDrawing,
                clearTrackedLine: onClearDisplayedRoute,
                loadCanvas: {
                    onLoadSavedCanvas($0)
                },
                dismissPicker: {},
                enterDrawSession: {
                    requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: savedCanvas.drawings))
                    onBeginDrawing()
                    onConsumeResolvedOpenAction()
                }
            )
            return
        }

        if let importedCanvas = resolveImportedGeoJSONResolvedMapOpenAction(input.resolvedOpenAction) {
            guard let savedCanvas = savedCanvases.first(where: { $0.id == importedCanvas.canvasID })
                ?? (try? canvasRepository.loadAllCanvases(userID: currentUserID).first(where: { $0.id == importedCanvas.canvasID })) else {
                onConsumeResolvedOpenAction()
                return
            }

            requestSavedCanvasOpenWithCloseCheck(
                regionID: input.selectedTarget?.canonicalRegionID,
                currentCanvasSourceID: drawingCanvasSession.currentCanvasSourceID,
                savedCanvas: savedCanvas,
                requestCanvasCloseIfDirty: onRequestCloseDrawing,
                clearTrackedLine: onClearDisplayedRoute,
                loadCanvas: {
                    onLoadSavedCanvas($0)
                },
                dismissPicker: {},
                enterDrawSession: {
                    requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: savedCanvas.drawings))
                    onBeginDrawing()
                    onConsumeResolvedOpenAction()
                }
            )
            return
        }

        if let communityCanvas = resolveCommunityCanvasResolvedMapOpenAction(input.resolvedOpenAction) {
            onRequestCloseDrawing {
                onClearDisplayedRoute()
                loadPublishedCanvasIntoSession(
                    regionID: communityCanvas.regionID,
                    title: communityCanvas.title,
                    notes: communityCanvas.notes,
                    drawings: communityCanvas.drawings,
                    drawingCanvasSession: drawingCanvasSession
                )
                requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: communityCanvas.drawings))
                applyPublishedCanvasOpenPresentation(
                    setDrawingCanvasVisible: onSetDrawingCanvasVisible,
                    setActivityState: onActivityStateChange
                )
                onConsumeResolvedOpenAction()
            }
            return
        }

        guard let resolvedAction = resolveRecordingResolvedMapOpenAction(input.resolvedOpenAction) else {
            return
        }
        switch resolvedAction {
        case let .open(payload):
            guard let savedRecording = savedRecordings.first(where: { $0.id == payload.recordingID })
                ?? recordingRepository.listAllSavedRecordings(forUserID: currentUserID).first(where: { $0.id == payload.recordingID }) else {
                onConsumeResolvedOpenAction()
                return
            }
            handleRecordingSelection(savedRecording, startTrackingOnDisplay: payload.startTrackingOnDisplay)
            onConsumeResolvedOpenAction()
        }
    }

    private func handleRecordingStatusChipTap() {
        guard recordingSnapshot.hasDraft else {
            return
        }
        enterRecordMode()
    }

    private func handleRecordTap() {
        Task {
            let outcome = await recordingEntryService.beginRouteRecordingForActiveRegion(
                hasActiveRegion: recordingRegionID != nil,
                sessionSnapshot: recordingSnapshot,
                locationState: locationInteractionState.locationState,
                activeRegionBounds: activeRegionBounds
            )
            switch outcome {
            case .blockedNoActiveRegion:
                break
            case .requestLocationPermission:
                authorizationController.requestWhenInUseAuthorization()
            case .enterRecordSession:
                enterRecordMode()
            case .notifyOutsideRegion:
                showToast("Location outside this region")
            case .notifyLocationUnavailable:
                showToast("Unable to get your current location")
            }
        }
    }

    private func handleStartOrResumeRecording() {
        Task {
            let pendingAction: PendingRecordingAction = resolveRecordingPrimaryAction(recordingSnapshot) == .start ? .start : .resume
            let outcome = recordingPermissionPipeline.prepareToRecord(
                action: pendingAction,
                notificationPermissionGranted: await notificationPermissionGranted(),
                locationPermission: locationInteractionState.locationState.permission,
                session: recordingSession,
                resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation
            )
            await handleRecordingPermissionOutcome(outcome)
        }
    }

    private func handleRecordingPermissionOutcome(_ outcome: RecordingPermissionPipelineOutcome) async {
        switch outcome {
        case .idle:
            break
        case .requestNotificationPermission:
            let granted = await requestNotificationPermission()
            let continuation = recordingPermissionPipeline.resolveNotificationPermissionResult(
                granted: granted,
                locationPermission: locationInteractionState.locationState.permission,
                session: recordingSession,
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation
            )
            await handleRecordingPermissionOutcome(continuation)
        case .requestLocationPermission:
            authorizationController.requestWhenInUseAuthorization()
        case let .continuePendingAction(action):
            await continuePendingRecordingAction(
                action: action,
                session: recordingSession,
                resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation,
                captureController: recordingCaptureController
            )
        }
    }

    private func handleCancelRecording() {
        if recordingSnapshot.shouldConfirmCancel {
            isPresentingRecordingCancelDialog = true
        } else {
            applyRecordingExit(.discard)
        }
    }

    private func handleSaveRecordingTap() {
        guard recordingSnapshot.canSave else {
            showToast("Pause before saving")
            return
        }
        routeFileName = recordingRepository.buildDefaultFileName(
            exportedAtEpochMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000),
            regionSlug: recordingSnapshot.regionMetadata?.regionSlug
        )
        isPresentingSaveRouteDialog = true
    }

    private func handleCloseRecording() {
        applyRecordingExit(.close)
    }

    private func applyRecordingExit(_ trigger: RecordingExitTrigger) {
        yama.applyRecordingExit(
            trigger: trigger,
            session: recordingSession,
            setActivityState: onActivityStateChange,
            captureController: recordingCaptureController,
            dismissSaveDialog: { isPresentingSaveRouteDialog = false },
            dismissCancelDialog: { isPresentingRecordingCancelDialog = false },
            clearPendingPermissionAction: recordingPermissionPipeline.clearPendingAction
        )
        if trigger != .close {
            refreshSavedRecordings()
        }
    }

    private func confirmSaveRecording() {
        let requestedFileName = routeFileName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canConfirmSaveRecordedRoute(recordingSnapshot, requestedFileName: requestedFileName) else {
            showToast("Pause before saving")
            return
        }
        do {
            let savedFileURL = try recordingRepository.saveRoute(
                userID: currentUserID,
                route: recordingSession.snapshotRoute(
                    name: recordingRepository.sanitizeRouteFileName(requestedFileName).replacingOccurrences(of: ".gpx", with: ""),
                    exportedAtEpochMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000),
                    nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                    notes: ""
                ),
                requestedFileName: requestedFileName
            )
            refreshSavedRecordings()
            showToast("Saved \(savedFileURL.lastPathComponent)")
            applyRecordingExit(.saveSuccess)
        } catch {
            showToast("Failed to save activity")
        }
    }

    private func cleanupRecordingExportDocument(_ exportDocument: ExportedRecordingDocument) {
        try? FileManager.default.removeItem(at: exportDocument.fileURL.deletingLastPathComponent())
        recordingExportDocument = nil
    }

    private func handleRecordingSelection(_ savedRecording: SavedRouteRecording, startTrackingOnDisplay: Bool) {
        savedRouteSelectionRequestToken += 1
        let requestToken = savedRouteSelectionRequestToken
        let contextKey = currentRecordingSelectionContextKey
        Task {
            let result = await openSavedRecordingForDisplay(
                repository: recordingRepository,
                savedRecording: savedRecording,
                selectionState: recordingSelectionState,
                startTrackingOnDisplay: startTrackingOnDisplay
            )
            guard requestToken == savedRouteSelectionRequestToken,
                  contextKey == currentRecordingSelectionContextKey else {
                return
            }
            switch result.action {
            case let .showNow(displayed):
                displayedSavedRecording = displayed
                requestGeometryCamera(target: resolveRecordedRouteGeometryCameraTarget(routePoints: displayed.points))
                onShowRoute(displayed.payload)
                onPresentSheet(nil)
            case let .defer(request):
                onQueuePendingRouteDisplay(request)
                onPresentSheet(nil)
                switch request {
                case let .awaitRecordingRegion(_, targetRegionID):
                    if let region = findRegion(in: rootAvailableRegion, regionID: targetRegionID) {
                        onOpenOnlineRegion(region)
                    }
                case let .awaitOfflineRegion(_, _, targetOfflineRegionID):
                    if let region = offlineRegions.first(where: { $0.id == targetOfflineRegionID }) {
                        onOpenOfflineRegion(region)
                    }
                }
            case let .showError(message):
                showToast(message)
            }
        }
    }

    private func handleRecordingDelete(_ savedRecording: SavedRouteRecording) {
        do {
            _ = try recordingRepository.deleteSavedRecording(userID: currentUserID, recording: savedRecording)
            refreshSavedRecordings()
            if displayedSavedRecording?.recording.id == savedRecording.id {
                displayedSavedRecording = nil
                onClearDisplayedRoute()
            }
        } catch {
            showToast("Failed to delete activity")
        }
    }

    private func openRecordingInfoEditor(_ savedRecording: SavedRouteRecording) {
        let state = openSavedRecordingInfoEditor(
            savedRecording: savedRecording,
            displayedSavedRoute: displayedSavedRecording
        )
        recordingInfoEditor = state.editor
        recordingInfoTitle = state.title
        recordingInfoNotes = state.notes
        recordingInfoStatsState = state.statsState
    }

    private func syncRecordingInfoEditorRestoration() {
        guard let restored = restoreRecordingInfoEditor(
            restoreState: makeRecordingInfoEditorRestoreState(
                editor: recordingInfoEditor,
                title: recordingInfoTitle,
                notes: recordingInfoNotes
            ),
            displayedSavedRoute: displayedSavedRecording,
            savedRecordings: savedRecordings
        ) else {
            if recordingInfoEditor != nil {
                dismissRecordingInfoEditor()
            }
            return
        }

        recordingInfoEditor = restored.editor
        recordingInfoTitle = restored.title
        recordingInfoNotes = restored.notes
        recordingInfoStatsState = restored.statsState
    }

    private func requestRecordingInfoDismiss() {
        if hasRecordingInfoChanges(
            editor: recordingInfoEditor,
            title: recordingInfoTitle,
            notes: recordingInfoNotes
        ) {
            isPresentingRecordingInfoDismissChanges = true
        } else {
            dismissRecordingInfoEditor()
        }
    }

    private func dismissRecordingInfoEditor() {
        recordingInfoEditor = nil
        recordingInfoTitle = ""
        recordingInfoNotes = ""
        recordingInfoStatsState = .unloaded
        isPresentingRecordingInfoDismissChanges = false
    }

    private func loadRecordingInfoStats() {
        guard let editor = recordingInfoEditor,
              recordingInfoStatsState != .loading else {
            return
        }
        if let loaded = loadedRecordingInfoStatsFromDisplayedRoute(
            savedRecordingID: editor.savedRecording.id,
            displayedSavedRoute: displayedSavedRecording
        ) {
            recordingInfoStatsState = loaded
            return
        }
        recordingInfoStatsState = .loading
        Task {
            recordingInfoStatsState = loadRecordingInfoStatsFromRepository(
                savedRecording: editor.savedRecording,
                repository: recordingRepository
            )
        }
    }

    private func confirmRecordingInfo() {
        guard let editor = recordingInfoEditor,
              canConfirmRecordingInfo(editor: editor, title: recordingInfoTitle) else {
            return
        }
        let hasChanges = hasRecordingInfoChanges(
            editor: editor,
            title: recordingInfoTitle,
            notes: recordingInfoNotes
        )
        if !hasChanges {
            dismissRecordingInfoEditor()
            return
        }
        do {
            let updatedRecording = try recordingRepository.updateSavedRecordingInfo(
                userID: currentUserID,
                recording: editor.savedRecording,
                requestedName: recordingInfoTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                requestedNotes: recordingInfoNotes
            )
            displayedSavedRecording = applyUpdatedRecordingInfoToDisplayedSavedRecording(
                displayedSavedRoute: displayedSavedRecording,
                originalRecordingID: editor.savedRecording.id,
                updatedRecording: updatedRecording
            )
            if let payload = displayedSavedRecording?.payload {
                onShowRoute(payload)
            }
            refreshSavedRecordings()
            dismissRecordingInfoEditor()
        } catch {
            showToast("Failed to update activity")
        }
    }

    private func handlePendingExternalFileOpenRequestIfNeeded() async {
        guard let request = pendingExternalFileOpenRequest else {
            return
        }

        defer {
            onConsumePendingExternalFileOpenRequest(request.requestToken)
        }

        switch request.kind {
        case .geoJSON:
            do {
                let outcome = try importGeoJSONCanvas(
                    sourceURL: request.url,
                    activeRegionID: input.selectedTarget?.canonicalRegionID,
                    planRegionResolver: planRegionResolver,
                    onImportGeoJSONCanvas: onImportGeoJSONCanvas,
                    onOpenRegionByID: onOpenRegionByID
                )
                onActivityStateChange(.default)
                showToast(outcome.successMessage(activeRegionID: input.selectedTarget?.canonicalRegionID))
                if let followupMessage = outcome.followupMessage {
                    showFollowupToast(followupMessage)
                }
            } catch {
                showToast(sharedMapImportErrorMessage(error, kind: .geoJSON))
            }
        case .gpx:
            do {
                let outcome = try importExternalGPXRecording(
                    sourceURL: request.url,
                    currentUserID: currentUserID,
                    activeRegionID: input.selectedTarget?.canonicalRegionID,
                    selectedTarget: input.selectedTarget,
                    rootAvailableRegion: rootAvailableRegion,
                    offlineRegions: offlineRegions,
                    repository: recordingRepository,
                    onOpenRegionByID: onOpenRegionByID
                )
                if let refreshedSavedRecordings = outcome.refreshedSavedRecordings {
                    savedRecordings = refreshedSavedRecordings
                } else {
                    refreshSavedRecordings()
                }
                onActivityStateChange(.default)
                showToast(outcome.successMessage(activeRegionID: input.selectedTarget?.canonicalRegionID))
                switch outcome.action {
                case let .showNow(displayed):
                    displayedSavedRecording = displayed
                    requestGeometryCamera(target: resolveRecordedRouteGeometryCameraTarget(routePoints: displayed.points))
                    onShowRoute(displayed.payload)
                case let .queuePending(pendingRequest):
                    onQueuePendingRouteDisplay(pendingRequest)
                case let .showError(message):
                    showFollowupToast(message)
                }
            } catch {
                showToast(sharedMapImportErrorMessage(error, kind: .gpx))
            }
        }
    }

    private func importRecording(_ sourceURL: URL) {
        isPresentingRecordingImport = false
        do {
            let activeRegionID = recordingRegionID
            let outcome = try importGPXRecording(
                sourceURL: sourceURL,
                currentUserID: currentUserID,
                activeRegionID: activeRegionID,
                rootAvailableRegion: rootAvailableRegion,
                repository: recordingRepository
            )
            if let refreshedSavedRecordings = outcome.refreshedSavedRecordings {
                savedRecordings = refreshedSavedRecordings
            }
            showToast(outcome.successMessage(activeRegionID: activeRegionID))
        } catch {
            showToast(sharedMapImportErrorMessage(error, kind: .gpx))
        }
    }

    private func enterRecordMode() {
        recordingSession.ensureDraft(regionMetadata: currentRecordingRegionMetadata)
        onActivityStateChange(.record)
    }

    private func resolveRecordingRegionMetadataForContinuation() -> RecordingRegionMetadata? {
        currentRecordingRegionMetadata
    }

    private func syncRecordingLocationContext(hasLocationPermission: Bool) {
        recordingRuntime.updateMapLocationContext(
            fallbackLocation: locationInteractionState.locationState.currentLocation,
            hasLocationPermission: hasLocationPermission
        )
    }

    private func notificationPermissionGranted() async -> Bool {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral)
            }
        }
    }

    private func requestNotificationPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    private func nowElapsedRealtimeMilliseconds() -> Int64 {
        Int64(ProcessInfo.processInfo.systemUptime * 1_000)
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        let permission = MapLocationPermissionState(authorizationStatus: status)
        syncCompassUpdates(for: permission)
        syncRecordingLocationContext(hasLocationPermission: permission.isAuthorized)
        apply(
            MapLocationInteractionPolicy.resolveAuthorizationChange(
                state: locationInteractionState,
                permission: permission,
                currentCamera: currentCamera,
                nowUptimeSeconds: ProcessInfo.processInfo.systemUptime,
                activeRegionBounds: activeRegionBounds
            )
        )
        syncRecordingLocationContext(hasLocationPermission: permission.isAuthorized)
        if !permission.isAuthorized, recordingSession.currentSnapshot().hasDraft {
            recordingCaptureController.pause()
            recordingSession.pause(
                nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                interruptionReason: .permissionLost,
                interruptionMessage: "Location permission required to continue recording"
            )
        }
        if recordingPermissionPipeline.pendingAction != nil, status != .notDetermined {
            Task {
                await handleRecordingPermissionOutcome(
                    recordingPermissionPipeline.resolveLocationPermissionResult(
                        granted: permission.isAuthorized,
                        session: recordingSession,
                        nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                        resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation
                    )
                )
            }
        }
    }

    private func syncCompassUpdates(for permission: MapLocationPermissionState? = nil) {
        let resolvedPermission = permission ?? locationInteractionState.locationState.permission
        guard scenePhase == .active else {
            compassController.stopUpdatingHeading()
            return
        }
        guard resolvedPermission.isAuthorized else {
            compassController.stopUpdatingHeading()
            compassHeadingDegrees = 0
            return
        }
        compassController.startUpdatingHeading()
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

    private func handleStyleLoaded(_ styleURI: String?, _ styleJSON: String?) {
        onStyleLoaded(styleURI, styleJSON)

        guard let loadedStyleURLString = normalizeMapDEMStyleURLString(styleURI),
              loadedStyleURLString == normalizeMapDEMStyleURLString(liveInput.activeStyleURLString) else {
            return
        }

        self.loadedDEMStyleURLString = loadedStyleURLString
        loadedDEMMapViewGeneration = demMapViewGeneration
        demStyleLoadGeneration &+= 1
        refreshBearingBoxElevation()
    }

    private func handleMapViewReady(_ mapView: MLNMapView) {
        let mapViewIdentity = ObjectIdentifier(mapView)
        if demMapViewIdentity != mapViewIdentity {
            demMapViewIdentity = mapViewIdentity
            demMapViewGeneration &+= 1
            loadedDEMMapViewGeneration = nil
            loadedDEMStyleURLString = nil
        }

        demQueryService.mapView = mapView
        refreshBearingBoxElevation()
    }

    private func handleBearingBoxExpandedChange(_ isExpanded: Bool) {
        isBearingBoxExpanded = isExpanded
        if !isExpanded {
            mapCrosshairElevationMeters = nil
            return
        }
        refreshBearingBoxElevation()
    }

    private func handleDEMStyleRequestChange() {
        let activeStyleURLString = normalizeMapDEMStyleURLString(liveInput.activeStyleURLString)
        guard loadedDEMStyleURLString != activeStyleURLString else {
            return
        }
        loadedDEMMapViewGeneration = nil
        loadedDEMStyleURLString = nil
        mapCrosshairElevationMeters = nil
    }

    private func queryDEMElevation(at point: GeoPoint) -> Double? {
        guard isDEMQueryReady,
              let rasterDEMSourceID else {
            return nil
        }
        return demQueryService.elevationMeters(
            sourceID: rasterDEMSourceID,
            latitude: point.latitude,
            longitude: point.longitude
        )
    }

    private func refreshBearingBoxElevation() {
        guard isDEMQueryReady,
              let request = MapBearingBoxContentProvider.pendingDEMQueryRequest(
                bearingBoxState: liveInput.bearingBoxState,
                rasterDEMSourceID: rasterDEMSourceID
              ) else {
            mapCrosshairElevationMeters = nil
            return
        }

        mapCrosshairElevationMeters = demQueryService.elevationMeters(for: request)
    }

    private func handleUserLocationChange(_ location: MapCurrentLocation) {
        recordingRuntime.updateMapLocationContext(
            fallbackLocation: location,
            hasLocationPermission: locationInteractionState.locationState.permission.isAuthorized
        )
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
        syncRecordingLocationContext(hasLocationPermission: locationInteractionState.locationState.permission.isAuthorized)
        apply(
            MapLocationInteractionPolicy.resolveLocationFailure(
                state: locationInteractionState
            )
        )
    }

    private func syncDrawingMapInteraction() {
        let interactionMode: DrawingOverlayInteractionMode
        switch (input.uiState.activityState, input.uiState.isDrawingCanvasVisible) {
        case (.draw, true):
            interactionMode = .draw
        case (.default, true):
            interactionMode = .browse
        default:
            interactionMode = .disabled
        }

        drawingMapBridge.updateInteraction(
            canvasState: drawingCanvasState,
            interactionMode: interactionMode,
            mapBearingDegrees: currentCamera.bearing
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
        drawingOverlayCameraVersion &+= 1
        syncDrawingMapInteraction()
    }

    private func handleCameraIdle(_ camera: SavedMapCamera) {
        observedCamera = camera
        bearingBoxCamera = camera
        requestedCamera = camera
        drawingOverlayCameraVersion &+= 1
        syncDrawingMapInteraction()
        refreshBearingBoxElevation()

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
        recordingRuntime.updateMapLocationContext(
            fallbackLocation: result.state.locationState.currentLocation,
            hasLocationPermission: result.state.locationState.permission.isAuthorized
        )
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

    private func handleConfirmUnsavedCanvasSave() {
        let saveDecision = resolveCanvasCloseSaveDecision(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: savedCanvases
        )

        if saveDecision.shouldOverwriteCurrent {
            Task {
                do {
                    _ = try await onSaveActiveCanvas(
                        saveDecision.requestedName,
                        drawingCanvasSession.currentCanvasNotes,
                        drawingCanvasSession.currentCanvasSourceID
                    )
                    onConfirmPendingCanvasClose()
                } catch {
                    showToast("Failed to save plan")
                }
            }
            return
        }

        canvasCloseSaveName = resolveCanvasCloseDialogPrefillName(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: savedCanvases
        )
        onHidePendingCanvasCloseDialog()
        isPresentingCanvasCloseSaveDialog = true
    }

    private func dismissCanvasCloseSaveDialog() {
        isPresentingCanvasCloseSaveDialog = false
        canvasCloseSaveName = ""
        onDismissPendingCanvasClose()
    }

    private func confirmCanvasCloseSaveDialog() {
        let requestedName = canvasCloseSaveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedName.isEmpty else {
            return
        }

        Task {
            do {
                _ = try await onSaveActiveCanvas(
                    requestedName,
                    drawingCanvasSession.currentCanvasNotes,
                    resolveCanvasIDForSave(
                        currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
                        currentCanvasName: drawingCanvasSession.currentCanvasName,
                        requestedName: requestedName
                    )
                )
                isPresentingCanvasCloseSaveDialog = false
                canvasCloseSaveName = ""
                onConfirmPendingCanvasClose()
            } catch {
                showToast("Failed to save plan")
            }
        }
    }

    private func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(for: .seconds(3))
            guard toastMessage == message else {
                return
            }
            toastMessage = nil
        }
    }

    private func showFollowupToast(_ message: String) {
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            showToast(message)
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
    let drawingBridge: DrawingMapBridge
    let drawingCanvasState: DrawingCanvasState
    let trackedLineDrawingID: String?
    let drawingOverlayCameraVersion: Int
    let displayedRoutePoints: [RecordedTrackPoint]
    let activeRecordingPoints: [RecordedTrackPoint]
    let geometryCameraRequest: MapSceneGeometryCameraRequest?
    let onStyleLoaded: (String?, String?) -> Void
    let onMapViewReady: (MLNMapView) -> Void
    let onCameraChanged: (SavedMapCamera) -> Void
    let onCameraIdle: (SavedMapCamera) -> Void
    let onUserLocationChange: (MapCurrentLocation) -> Void
    let onUserLocationFailure: () -> Void
    let onGesturePanBegan: () -> Void

    var body: some View {
        ZStack {
            MapSceneRenderSurface(
                state: MapSceneRenderSurfaceState(
                    input: input,
                    displayedRoutePoints: displayedRoutePoints,
                    activeRecordingPoints: activeRecordingPoints,
                    geometryCameraRequest: geometryCameraRequest
                ),
                mapBridge: mapBridge,
                drawingBridge: drawingBridge,
                height: nil,
                cornerRadius: 0,
                showsBorder: false,
                showsModeBadge: false,
                onStyleLoaded: onStyleLoaded,
                onMapViewReady: onMapViewReady,
                onCameraChanged: onCameraChanged,
                onCameraIdle: onCameraIdle,
                onUserLocationChange: onUserLocationChange,
                onUserLocationFailure: onUserLocationFailure,
                onGesturePanBegan: onGesturePanBegan
            )

            if input.uiState.isDrawingCanvasVisible {
                DrawingMapCanvasOverlay(
                    bridge: drawingBridge,
                    canvasState: drawingCanvasState,
                    trackedLineDrawingID: trackedLineDrawingID,
                    cameraVersion: drawingOverlayCameraVersion
                )
            }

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
    let recordingSnapshot: RecordingSessionSnapshot
    let drawingCanvasState: DrawingCanvasState
    let selectedPoiDistanceDisplay: String?
    let trackedLineTarget: TrackedLineTarget?
    let displayedSavedRecording: DisplayedSavedRecording?
    let recordedDurationMilliseconds: Int64?
    let recordingStats: RecordedRouteStats?
    let toastMessage: String?
    let isBearingBoxExpanded: Bool
    let onBack: () -> Void
    let onPresentDialog: (MapSceneDialog?) -> Void
    let onPresentSheet: (MapSceneSheet?) -> Void
    let onDownloadRegionTap: () -> Void
    let onBearingBoxExpandedChange: (Bool) -> Void
    let onLocationTap: () -> Void
    let onPlanTap: () -> Void
    let onRecordTap: () -> Void
    let onRecordingsTap: () -> Void
    let onRecordingStatusTap: () -> Void
    let onStartOrResumeRecording: () -> Void
    let onPauseRecording: () -> Void
    let onCancelRecording: () -> Void
    let onSaveRecording: () -> Void
    let onCloseRecording: () -> Void
    let onSetDrawingCanvasVisible: (Bool) -> Void
    let onSetDisplayedRouteVisible: (Bool) -> Void
    let onOpenCanvasPicker: () -> Void
    let onOpenCanvasInfo: () -> Void
    let onOpenCanvasInfoFromMap: () -> Void
    let onSaveCanvas: () -> Void
    let onExportCanvas: () -> Void
    let onUndoCanvas: () -> Void
    let onRedoCanvas: () -> Void
    let onClearCanvas: () -> Void
    let onCancelActiveShape: () -> Void
    let onCompleteActiveShape: () -> Void
    let onDeselectSelectedDrawing: () -> Void
    let onEditSelectedDrawingTitle: () -> Void
    let onShowSelectedDrawingStats: () -> Void
    let onTrackSelectedDrawing: () -> Void
    let onCloseDrawing: () -> Void
    let onSavedRouteInfoTap: () -> Void
    let onTrackSavedRouteTap: () -> Void
    let onCloseSavedRouteTap: () -> Void
    let onStopLineTracking: () -> Void
    let onToast: (String) -> Void

    @State private var isActionDockExpanded = false
    @State private var isOverlayVisible = true
    @State private var isLineTrackingActive = false
    @State private var lineTrackingDisplay: String?

    private var chromeInput: MapSceneInput {
        input.copy(
            lineTrackingDisplay: .some(lineTrackingDisplay),
            isLineTrackingActive: isLineTrackingActive
        )
    }

    private var bearingBoxState: MapBearingBoxPresentationState {
        MapBearingBoxPresentationState(input: chromeInput, isExpandedOverride: isBearingBoxExpanded)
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
                    ConnectionStatusBanner(translucent: true)
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                }

                ZStack(alignment: .top) {
                    HStack(alignment: .top) {
                        if chromeStatusState.showsRecordingChip {
                            MapSceneRecordingStatusChipView(isPaused: chromeStatusState.isRecordingPaused, onTap: onRecordingStatusTap)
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
                                onBearingBoxExpandedChange(!isBearingBoxExpanded)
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
                .padding(.top, 16)
                .padding(.leading, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            if chromePlacement.showsMapboxLogo {
                MapboxLogoOverlayView()
                    .padding(.leading, 100)
                    .padding(.bottom, 2)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }

            if chromePlacement.showsActionArea {
                recordingActionArea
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
            isActionDockExpanded = input.isActionDockExpanded
            isOverlayVisible = input.uiState.isDrawingCanvasVisible || (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
            isLineTrackingActive = input.isLineTrackingActive
            lineTrackingDisplay = input.lineTrackingDisplay
        }
        .onChange(of: input.isLineTrackingActive) { _, value in
            isLineTrackingActive = value
        }
        .onChange(of: input.lineTrackingDisplay) { _, value in
            lineTrackingDisplay = value
        }
        .onChange(of: input.uiState.isDrawingCanvasVisible) { _, _ in
            isOverlayVisible = input.uiState.isDrawingCanvasVisible || (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
        }
        .onChange(of: input.uiState.isDisplayedRouteVisible) { _, _ in
            isOverlayVisible = input.uiState.isDrawingCanvasVisible || (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
        }
        .onChange(of: input.routeDisplay.displayedRoute) { _, _ in
            isOverlayVisible = input.uiState.isDrawingCanvasVisible || (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
        }
    }

    @ViewBuilder
    private var recordingActionArea: some View {
        let dock = MapSceneActionDockView(
            state: actionDockState,
            onMenuTap: {
                isActionDockExpanded.toggle()
            },
            onMainMenuTap: onBack,
            onPlansTap: onOpenCanvasPicker,
            onRecordingsTap: onRecordingsTap,
            onRecordTap: onRecordTap,
            onPlanTap: onPlanTap,
            onCollabPlanTap: {
                onPresentDialog(.collaborationPlan)
            },
            onDownloadRegionTap: onDownloadRegionTap,
            onLayersTap: {
                onPresentSheet(.layers)
            },
            onOverlayToggle: {
                let nextVisibility = resolveNextOverlayVisibility(
                    isDrawingCanvasVisible: input.uiState.isDrawingCanvasVisible,
                    hasDisplayedRoute: input.routeDisplay.displayedRoute != nil,
                    isDisplayedRouteVisible: input.uiState.isDisplayedRouteVisible
                )
                isOverlayVisible = nextVisibility
                onSetDrawingCanvasVisible(nextVisibility)
                if input.routeDisplay.displayedRoute != nil {
                    onSetDisplayedRouteVisible(nextVisibility)
                }
            },
            onStopLineTracking: {
                isLineTrackingActive = false
                lineTrackingDisplay = nil
                onStopLineTracking()
            },
            onLocationTap: onLocationTap
        )

        ZStack(alignment: chromePlacement.actionDockSide.actionAreaAlignment) {
            if actionDockState.isExpanded {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        isActionDockExpanded = false
                    }
            }

            if shouldShowDrawingPalette(
                activityState: input.uiState.activityState,
                isActionDockExpanded: actionDockState.isExpanded
            ) {
                drawingDockAccessoryRow(dock: dock)
            } else if shouldShowBrowseSelectedDrawingPalette(
                activityState: input.uiState.activityState,
                isActionDockExpanded: actionDockState.isExpanded,
                isDrawingCanvasVisible: input.uiState.isDrawingCanvasVisible,
                selectedDrawing: selectedDrawing
            ), let selectedDrawing {
                dockAccessoryRow(dock: dock) {
                    BrowseSelectedDrawingPaletteView(
                        drawing: selectedDrawing,
                        selectedPoiDistanceDisplay: selectedPoiDistanceDisplay,
                        canTrackSelectedLine: selectedDrawing.isTrackableLineDrawing,
                        isTrackingSelectedLine: isTrackingSelectedDrawing(
                            selectedDrawing: selectedDrawing,
                            trackedLineTarget: trackedLineTarget
                        ),
                        onShowStats: onShowSelectedDrawingStats,
                        onTrackSelectedLine: onTrackSelectedDrawing
                    )
                }
            } else if shouldShowNormalModeCanvasInfoPalette(
                activityState: input.uiState.activityState,
                isActionDockExpanded: actionDockState.isExpanded,
                isDrawingCanvasVisible: input.uiState.isDrawingCanvasVisible,
                hasCanvasContent: drawingCanvasState.hasCanvasContent,
                selectedDrawing: selectedDrawing
            ) {
                dockAccessoryRow(dock: dock) {
                    NormalModeCanvasInfoPaletteView(onOpenInfo: onOpenCanvasInfoFromMap)
                }
            } else if input.uiState.activityState == .record && !actionDockState.isExpanded {
                dockAccessoryRow(dock: dock) {
                    RecordingPaletteView(
                        snapshot: recordingSnapshot,
                        recordedDurationMilliseconds: recordedDurationMilliseconds,
                        stats: recordingStats,
                        onStartOrResume: onStartOrResumeRecording,
                        onPause: onPauseRecording,
                        onCancel: onCancelRecording,
                        onSave: onSaveRecording,
                        onClose: onCloseRecording
                    )
                }
            } else if shouldShowSavedRoutePalette(
                activityState: input.uiState.activityState,
                isActionDockExpanded: actionDockState.isExpanded,
                displayedSavedRoute: displayedSavedRecording
            ), let displayedSavedRecording {
                dockAccessoryRow(dock: dock) {
                    SavedRoutePaletteView(
                        displayedSavedRoute: displayedSavedRecording,
                        onInfo: onSavedRouteInfoTap,
                        onTrackRoute: onTrackSavedRouteTap,
                        onClose: onCloseSavedRouteTap
                    )
                }
            } else {
                dock
            }
        }
    }

    @ViewBuilder
    private func drawingDockAccessoryRow(dock: MapSceneActionDockView) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if actionDockState.side == .bottomLeft {
                dock
                drawingPaletteAccessory(alignment: .leading)
            } else {
                drawingPaletteAccessory(alignment: .trailing)
                dock
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var selectedDrawing: MapDrawing? {
        guard let selectedDrawingID = drawingCanvasState.selectedDrawingID else {
            return nil
        }
        return drawingCanvasState.drawings.first { $0.id == selectedDrawingID }
    }

    @ViewBuilder
    private func drawingPaletteAccessory(alignment: Alignment) -> some View {
        DrawingPaletteView(
            canvasState: drawingCanvasState,
            selectedPoiDistanceDisplay: selectedPoiDistanceDisplay,
            isTrackingSelectedLine: isTrackingSelectedDrawing(
                selectedDrawing: selectedDrawing,
                trackedLineTarget: trackedLineTarget
            ),
            onToolSelected: { drawingCanvasState.setTool($0) },
            onColorSelected: { drawingCanvasState.setColor($0) },
            onOpenCanvasPicker: onOpenCanvasPicker,
            onOpenCanvasInfo: onOpenCanvasInfo,
            onSave: onSaveCanvas,
            onExport: onExportCanvas,
            onUndo: onUndoCanvas,
            onRedo: onRedoCanvas,
            onClear: onClearCanvas,
            onCancelActiveShape: onCancelActiveShape,
            onCompleteActiveShape: onCompleteActiveShape,
            onDeselectSelectedDrawing: onDeselectSelectedDrawing,
            onEditSelectedDrawingTitle: onEditSelectedDrawingTitle,
            onShowSelectedDrawingStats: onShowSelectedDrawingStats,
            onTrackSelectedLine: onTrackSelectedDrawing,
            onClose: onCloseDrawing
        )
        .frame(maxWidth: .infinity, alignment: alignment)
    }

    @ViewBuilder
    private func dockAccessoryRow<Accessory: View>(
        dock: MapSceneActionDockView,
        @ViewBuilder accessory: () -> Accessory
    ) -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            if actionDockState.side == .bottomLeft {
                dock
                accessory()
            } else {
                accessory()
                dock
            }
        }
    }
}
