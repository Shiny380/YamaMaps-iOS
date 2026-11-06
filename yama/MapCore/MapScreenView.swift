import CoreLocation
import MapLibre
import SwiftUI
import UIKit
import UserNotifications

func shouldRenderDrawingMapOverlay(
    isDrawingCanvasVisible: Bool,
    isDrawingOverlayReady: Bool
) -> Bool {
    isDrawingCanvasVisible && isDrawingOverlayReady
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
    let sessionHealth: AuthSessionHealth
    let isMapVisible: Bool
    let drawingCanvasSession: DrawingCanvasSessionState
    let savedCanvases: [SavedCanvas]
    let cloudOnlyPlanRows: [CloudOnlyPlanRow]
    let cloudOnlyActivities: [CloudOnlyActivityRow]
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
    let onSharingProFeatureRequired: (GeoJSONSharingProFeature) -> Void
    let onActivityStateChange: (MapActivityState) -> Void
    let onRecordingChanged: () -> Void
    let activitySyncStateForRecording: (SavedRouteRecording) -> ActivitySyncState?
    let onActivitySyncAction: (LibraryActivitySyncAction, SavedRouteRecording) async throws -> Bool
    let onDeleteSavedRecording: (SavedRouteRecording, Bool) async throws -> Void
    let onBeginDrawing: () -> Void
    let onRequestCloseDrawing: (@escaping @MainActor @Sendable () -> Void) -> Void
    let onConfirmPendingCanvasClose: () -> Void
    let onDismissPendingCanvasClose: () -> Void
    let onHidePendingCanvasCloseDialog: () -> Void
    let onSetDrawingCanvasVisible: (Bool) -> Void
    let onSetDisplayedRouteVisible: (Bool) -> Void
    let onLoadSavedCanvas: (SavedCanvas) -> Void
    let onDeleteSavedCanvas: (SavedCanvas, Bool) async throws -> Void
    let onOpenCloudPlan: (CloudOnlyPlanRow) async throws -> Void
    let onRestoreCloudPlan: (CloudOnlyPlanRow) async throws -> SavedCanvas
    let onOpenCloudActivity: (CloudOnlyActivityRow) async throws -> Void
    let onRestoreRemoteActivity: (CloudOnlyActivityRow) async throws -> SavedRouteRecording?
    let onSaveCloudOnlyActivity: (CloudOnlyActivitySource, String, String) async throws -> SavedRouteRecording
    let onSaveActiveCanvas: (_ name: String, _ notes: String?, _ overwriteCanvasID: String?, _ intent: CanvasSaveIntent) async throws -> SavedCanvas?
    let onCreateCanvasCopy: (SavedCanvas, String, Bool) async throws -> SavedCanvas
    let onRefreshPlanSharing: () async -> Void
    let onApplyDraftCanvasInfo: (_ title: String, _ notes: String) -> Void
    let onUpdateSavedCanvasInfo: (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas
    let onManagedSavedCanvas: (SavedCanvas) -> Void
    let geoJSONSyncCoordinator: GeoJSONSyncCoordinator?
    let geoJSONSharingDataSource: GeoJSONCloudAPI?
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
    let cachedProfileAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshProfileAvatarData: @MainActor @Sendable (String) async -> Data?
    let onStyleLoaded: (String?, String?) -> Void
    let onSaveCamera: (SavedMapCamera, MapOpenKey) -> Void

    @Environment(\.scenePhase) private var scenePhase

    private let recordingRepository = RecordingGPXRepository()
    private let canvasRepository = CanvasRepository()

    @State private var recordingRuntime = RecordingRuntime.shared
    @State private var authorizationController = MapLocationAuthorizationController()
    @State private var passiveLocationFeed = MapPassiveLocationFeedService(
        provider: MapScreenPassiveLocationProvider()
    )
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
    @State private var recordingInfoSyncState: ActivitySyncState?
    @State private var isRecordingInfoEditorPresentedFromPicker = false
    @State private var recordingInfoStatsState: RecordingInfoStatsState = .unloaded
    @State private var recordingInfoTitle = ""
    @State private var recordingInfoNotes = ""
    @State private var recordingTitle = ""
    @State private var recordingSaveStartedAtEpochMilliseconds: Int64?
    @State private var isPresentingSaveRouteDialog = false
    @State private var isPresentingRecordingCancelDialog = false
    @State private var isPresentingRecordingInfoDismissChanges = false
    @State private var isPresentingRecordingImport = false
    @State private var isSavingCloudOnlyActivity = false
    @State private var isPresentingCanvasCloseSaveDialog = false
    @State private var canvasCloseSaveName = ""
    @State private var canvasCloseCloudOnlyPlanSaveChoice: CloudOnlyPlanSaveChoice = .updateCloud
    @State private var canvasCloseSyncCopyToCloud = false
    @State private var recordingExportDocument: ExportedRecordingDocument?
    @State private var canvasCoordinator: MapScreenCanvasCoordinator
    @State private var savedRouteSelectionRequestToken = 0
    @State private var liveRecordingStats: LiveRecordingStats?
    @State private var drawingOverlayCameraVersion = 0
    @State private var isBearingBoxExpanded = false
    @State private var mapCrosshairElevationMeters: Double?
    @State private var demQueryService = MapLibreMapViewDEMQueryService()
    @State private var demMapViewIdentity: ObjectIdentifier?
    @State private var demMapViewGeneration = 0
    @State private var loadedDEMMapViewGeneration: Int?
    @State private var loadedDEMStyleURLString: String?
    @State private var demStyleLoadGeneration = 0
    @State private var hasStartedOnlineStyle = false

    init(
        input: MapSceneInput,
        sessionHealth: AuthSessionHealth = .healthy,
        isMapVisible: Bool = true,
        drawingCanvasSession: DrawingCanvasSessionState,
        savedCanvases: [SavedCanvas],
        cloudOnlyPlanRows: [CloudOnlyPlanRow],
        cloudOnlyActivities: [CloudOnlyActivityRow],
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
        onSharingProFeatureRequired: @escaping (GeoJSONSharingProFeature) -> Void,
        onActivityStateChange: @escaping (MapActivityState) -> Void,
        onRecordingChanged: @escaping () -> Void,
        activitySyncStateForRecording: @escaping (SavedRouteRecording) -> ActivitySyncState?,
        onActivitySyncAction: @escaping (LibraryActivitySyncAction, SavedRouteRecording) async throws -> Bool,
        onDeleteSavedRecording: @escaping (SavedRouteRecording, Bool) async throws -> Void,
        onBeginDrawing: @escaping () -> Void,
        onRequestCloseDrawing: @escaping (@escaping @MainActor @Sendable () -> Void) -> Void,
        onConfirmPendingCanvasClose: @escaping () -> Void,
        onDismissPendingCanvasClose: @escaping () -> Void,
        onHidePendingCanvasCloseDialog: @escaping () -> Void,
        onSetDrawingCanvasVisible: @escaping (Bool) -> Void,
        onSetDisplayedRouteVisible: @escaping (Bool) -> Void,
        onLoadSavedCanvas: @escaping (SavedCanvas) -> Void,
        onDeleteSavedCanvas: @escaping (SavedCanvas, Bool) async throws -> Void,
        onOpenCloudPlan: @escaping (CloudOnlyPlanRow) async throws -> Void,
        onRestoreCloudPlan: @escaping (CloudOnlyPlanRow) async throws -> SavedCanvas,
        onOpenCloudActivity: @escaping (CloudOnlyActivityRow) async throws -> Void,
        onRestoreRemoteActivity: @escaping (CloudOnlyActivityRow) async throws -> SavedRouteRecording?,
        onSaveCloudOnlyActivity: @escaping (CloudOnlyActivitySource, String, String) async throws -> SavedRouteRecording,
        onSaveActiveCanvas: @escaping (_ name: String, _ notes: String?, _ overwriteCanvasID: String?, _ intent: CanvasSaveIntent) async throws -> SavedCanvas?,
        onCreateCanvasCopy: @escaping (SavedCanvas, String, Bool) async throws -> SavedCanvas = { _, _, _ in
            throw SavedCanvasManagementUnavailableError()
        },
        onRefreshPlanSharing: @escaping () async -> Void = {},
        onApplyDraftCanvasInfo: @escaping (_ title: String, _ notes: String) -> Void,
        onUpdateSavedCanvasInfo: @escaping (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas,
        onManagedSavedCanvas: @escaping (SavedCanvas) -> Void,
        geoJSONSyncCoordinator: GeoJSONSyncCoordinator?,
        geoJSONSharingDataSource: GeoJSONCloudAPI? = nil,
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
        cachedProfileAvatarData: @escaping @MainActor @Sendable (String?) -> Data? = { _ in nil },
        refreshProfileAvatarData: @escaping @MainActor @Sendable (String) async -> Data? = { _ in nil },
        onStyleLoaded: @escaping (String?, String?) -> Void,
        onSaveCamera: @escaping (SavedMapCamera, MapOpenKey) -> Void
    ) {
        self.input = input
        self.sessionHealth = sessionHealth
        self.isMapVisible = isMapVisible
        self.drawingCanvasSession = drawingCanvasSession
        self.savedCanvases = savedCanvases
        self.cloudOnlyPlanRows = cloudOnlyPlanRows
        self.cloudOnlyActivities = cloudOnlyActivities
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
        self.onSharingProFeatureRequired = onSharingProFeatureRequired
        self.onActivityStateChange = onActivityStateChange
        self.onRecordingChanged = onRecordingChanged
        self.activitySyncStateForRecording = activitySyncStateForRecording
        self.onActivitySyncAction = onActivitySyncAction
        self.onDeleteSavedRecording = onDeleteSavedRecording
        self.onBeginDrawing = onBeginDrawing
        self.onRequestCloseDrawing = onRequestCloseDrawing
        self.onConfirmPendingCanvasClose = onConfirmPendingCanvasClose
        self.onDismissPendingCanvasClose = onDismissPendingCanvasClose
        self.onHidePendingCanvasCloseDialog = onHidePendingCanvasCloseDialog
        self.onSetDrawingCanvasVisible = onSetDrawingCanvasVisible
        self.onSetDisplayedRouteVisible = onSetDisplayedRouteVisible
        self.onLoadSavedCanvas = onLoadSavedCanvas
        self.onDeleteSavedCanvas = onDeleteSavedCanvas
        self.onOpenCloudPlan = onOpenCloudPlan
        self.onRestoreCloudPlan = onRestoreCloudPlan
        self.onOpenCloudActivity = onOpenCloudActivity
        self.onRestoreRemoteActivity = onRestoreRemoteActivity
        self.onSaveCloudOnlyActivity = onSaveCloudOnlyActivity
        self.onSaveActiveCanvas = onSaveActiveCanvas
        self.onCreateCanvasCopy = onCreateCanvasCopy
        self.onRefreshPlanSharing = onRefreshPlanSharing
        self.onApplyDraftCanvasInfo = onApplyDraftCanvasInfo
        self.onUpdateSavedCanvasInfo = onUpdateSavedCanvasInfo
        self.onManagedSavedCanvas = onManagedSavedCanvas
        self.geoJSONSyncCoordinator = geoJSONSyncCoordinator
        self.geoJSONSharingDataSource = geoJSONSharingDataSource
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
        self.cachedProfileAvatarData = cachedProfileAvatarData
        self.refreshProfileAvatarData = refreshProfileAvatarData
        self.onStyleLoaded = onStyleLoaded
        self.onSaveCamera = onSaveCamera
        _canvasCoordinator = State(initialValue: MapScreenCanvasCoordinator(
            dependencies: .init(
                drawingCanvasSession: drawingCanvasSession,
                recordingRepository: RecordingGPXRepository(),
                onBeginDrawing: onBeginDrawing,
                onRequestCloseDrawing: onRequestCloseDrawing,
                onLoadSavedCanvas: onLoadSavedCanvas,
                onDeleteSavedCanvas: onDeleteSavedCanvas,
                onSaveActiveCanvas: onSaveActiveCanvas,
                onCreateCanvasCopy: onCreateCanvasCopy,
                onRefreshPlanSharing: onRefreshPlanSharing,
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
                onActivityStateChange: onActivityStateChange,
                onPresentCanvasView: {
                    applyCanvasViewPresentation(
                        setDrawingCanvasVisible: onSetDrawingCanvasVisible,
                        setActivityState: onActivityStateChange
                    )
                }
            )
        ))
    }

    private var recordingSession: RecordingSessionStore {
        recordingRuntime.session
    }

    private var recordingEntryService: RecordingEntryService {
        recordingRuntime.entryService
    }

    private var recordingSnapshot: RecordingSessionSnapshot {
        recordingSession.snapshot
    }

    private var recordedDurationMilliseconds: Int64? {
        guard recordingSnapshot.hasDraft else {
            return nil
        }
        return liveRecordingStats?.recordedDurationMilliseconds
    }

    private var recordingStats: RecordedRouteStats? {
        liveRecordingStats?.routeStats
    }

    private func refreshLiveRecordingStats() {
        let snapshot = recordingSession.currentSnapshot()
        guard snapshot.status == .recording else {
            return
        }
        liveRecordingStats = calculateLiveRecordingStats(
            hasRecordedPoints: !snapshot.points.isEmpty,
            routeTotals: snapshot.routeTotals,
            recordedDurationMilliseconds: recordingSession.recordedDurationMilliseconds(
                nowElapsedRealtimeMilliseconds: Int64(ProcessInfo.processInfo.systemUptime * 1_000)
            )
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

    private var recordingInfoEditorSheet: Binding<RecordingInfoEditorSession?> {
        Binding(
            get: {
                isRecordingInfoEditorPresentedFromPicker ? nil : recordingInfoEditor
            },
            set: { editor in
                if editor == nil {
                    dismissRecordingInfoEditor()
                }
            }
        )
    }

    private var recordingInfoEditorPickerSheet: Binding<RecordingInfoEditorSession?> {
        Binding(
            get: {
                isRecordingInfoEditorPresentedFromPicker ? recordingInfoEditor : nil
            },
            set: { editor in
                if editor == nil {
                    dismissRecordingInfoEditor()
                }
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

    private var mapPlanRows: [LibraryPlanRow] {
        let regionID = input.selectedTarget?.canonicalRegionID ?? ""
        let local = savedCanvases.map {
            LibraryPlanRow.local(LibraryCanvasRow(
                regionID: $0.regionID,
                regionDisplayLabel: input.activeRegionName ?? $0.regionID,
                updatedAtEpochMilliseconds: $0.updatedAtEpochMilliseconds,
                canvas: $0
            ))
        }
        let cloud = cloudOnlyPlans(forRegionID: regionID, from: cloudOnlyPlanRows)
            .map(LibraryPlanRow.cloud)
        return (local + cloud).sorted(by: libraryPlanRowTimestampDescending)
    }

    private var mapRecordingRows: [LibraryRecordingRow] {
        savedRecordings.map {
            LibraryRecordingRow(
                regionID: recordingRegionID ?? "",
                regionDisplayLabel: recordingRegionLabel ?? "",
                createdAtEpochMilliseconds: $0.savedAtEpochMilliseconds,
                recording: $0,
                activitySyncState: activitySyncStateForRecording($0)
            )
        }
    }

    private var mapCloudOnlyActivities: [CloudOnlyActivityRow] {
        filteredCloudOnlyActivities(forRegionID: recordingRegionID, from: cloudOnlyActivities)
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

    private var isDrawingOverlayReady: Bool {
        isDEMQueryReady
    }

    private var demQueryContextKey: CanvasDEMQueryContextKey {
        CanvasDEMQueryContextKey(
            isMapReady: isDEMQueryReady,
            rasterDEMSourceID: rasterDEMSourceID,
            styleURLString: liveInput.activeStyleURLString,
            styleLoadGeneration: demStyleLoadGeneration
        )
    }

    @ViewBuilder
    private var mapContent: some View {
        ZStack {
            MapScreenSurfaceView(
                input: liveInput,
                canLoadOnlineStyle: sessionHealth == .healthy,
                hasStartedOnlineStyle: hasStartedOnlineStyle,
                isForeground: scenePhase == .active && isMapVisible,
                containerState: containerState,
                mapBridge: offlineRegionMapBridge,
                drawingBridge: drawingMapBridge,
                drawingCanvasState: drawingCanvasState,
                trackedLineDrawingID: canvasCoordinator.trackedLineDrawingID(),
                drawingOverlayCameraVersion: drawingOverlayCameraVersion,
                isDrawingOverlayReady: isDrawingOverlayReady,
                displayedRoutePoints: input.uiState.isDisplayedRouteVisible ? (displayedSavedRecording?.points ?? []) : [],
                isTrackingDisplayedRoute: canvasCoordinator.isTrackingDisplayedSavedRoute(),
                activeRecordingPoints: input.uiState.activityState == .record ? recordingSnapshot.points : [],
                geometryCameraRequest: geometryCameraRequest,
                onStyleLoaded: handleStyleLoaded,
                onMapViewReady: handleMapViewReady,
                onCameraChanged: handleCameraChanged,
                onCameraIdle: handleCameraIdle,
                onGeometryCameraApplied: handleGeometryCameraApplied,
                onGesturePanBegan: handleGesturePanBegan
            )
            .ignoresSafeArea(edges: .all)
            .tutorialTarget(.mapCanvas)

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
                canSaveCanvas: canvasCoordinator.canSaveCurrentCanvas,
                canCopyOrExportCanvas: canvasCoordinator.canCopyOrExportCurrentCanvas,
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
                onPlanTap: canvasCoordinator.beginPlanning,
                onRecordTap: handleRecordTap,
                onRecordingsTap: { onPresentSheet(.recordingPicker) },
                onRecordingStatusTap: handleRecordingStatusChipTap,
                onStartOrResumeRecording: handleStartOrResumeRecording,
                onPauseRecording: {
                    Task { await recordingRuntime.handleRecordingAction(.pause) }
                },
                onCancelRecording: handleCancelRecording,
                onSaveRecording: handleSaveRecordingTap,
                onCloseRecording: handleCloseRecording,
                onSetDrawingCanvasVisible: onSetDrawingCanvasVisible,
                onSetDisplayedRouteVisible: onSetDisplayedRouteVisible,
                onOpenCanvasPicker: canvasCoordinator.openCanvasPicker,
                onOpenCanvasInfo: {
                    canvasCoordinator.openCanvasInfoFromMap()
                },
                onOpenCanvasInfoFromMap: canvasCoordinator.openCanvasInfoFromMap,
                onSaveCanvas: canvasCoordinator.openCanvasSaveDialog,
                onExportCanvas: canvasCoordinator.openCanvasExport,
                onUndoCanvas: { drawingCanvasState.undo() },
                onRedoCanvas: { drawingCanvasState.redo() },
                onDeleteSelectedDrawing: { drawingCanvasState.deleteSelectedDrawing() },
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
                    guard let displayedSavedRecording,
                          !displayedSavedRecording.isTransient || displayedSavedRecording.cloudOnlyActivitySource != nil else {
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
    }

    private var presentedMapContent: some View {
        mapContent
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
                rows: mapRecordingRows,
                cloudOnlyActivities: mapCloudOnlyActivities,
                regionName: recordingRegionLabel,
                onDismiss: { onPresentSheet(nil) },
                onImport: { isPresentingRecordingImport = true },
                onOpen: { handleRecordingSelection($0, startTrackingAfterDisplay: false) },
                onTrack: { handleRecordingSelection($0, startTrackingAfterDisplay: true) },
                onExport: {
                    onPresentSheet(nil)
                    do {
                        recordingExportDocument = try buildRecordingExportDocument(
                            $0,
                            repository: recordingRepository
                        )
                    } catch {
                        showToast("GPX export failed")
                    }
                },
                onInfo: { openRecordingInfoEditor($0, fromPicker: true) },
                onDelete: handleRecordingDelete,
                onCloudActivityOpenRequested: openCloudActivity,
                onRemoteActivityRestoreRequested: { row in
                    _ = await restoreRemoteActivity(row)
                }
            )
            .sheet(item: recordingInfoEditorPickerSheet) { editor in
                recordingInfoEditorView(editor)
            }
        }
        .sheet(isPresented: isShowingSaveRouteDialog) {
            RecordingSaveDialogView(
                title: $recordingTitle,
                onDismiss: {
                    recordingSaveStartedAtEpochMilliseconds = nil
                    isPresentingSaveRouteDialog = false
                },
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
                showsCloudOnlyOptions: currentCanvasSaveMode().showsCloudOptions,
                copyOnly: currentCanvasSaveMode().requiresCopy,
                canCreateCopy: currentCanvasCanCopyOrExport(),
                cloudOnlyPlanSaveChoice: $canvasCloseCloudOnlyPlanSaveChoice,
                syncCopyToCloud: $canvasCloseSyncCopyToCloud,
                onDismiss: dismissCanvasCloseSaveDialog,
                onConfirm: confirmCanvasCloseSaveDialog
            )
            .presentationDetents([.height(currentCanvasSaveMode().showsCloudOptions ? 340 : 220), .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: isShowingRecordingImportPicker) {
            RecordingImportDocumentPicker(
                onPick: importRecording,
                onCancel: { isPresentingRecordingImport = false }
            )
            .ignoresSafeArea()
        }
        .sheet(item: recordingInfoEditorSheet) { editor in
            recordingInfoEditorView(editor)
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
    }

    private var effectedMapContent: some View {
        presentedMapContent
            .mapScreenCanvasPresentations(
            coordinator: canvasCoordinator,
            actionDockSide: input.uiState.actionDockSide,
            planRows: mapPlanRows,
            currentUserID: currentUserID,
            sharingDataSource: geoJSONSharingDataSource,
            currentUserHasActivePro: entitlements.hasActivePro,
            onSharingProFeatureRequired: onSharingProFeatureRequired,
            onCloudPlanOpenRequested: openCloudPlan,
            onCloudPlanRestoreRequested: restoreCloudPlan,
            cachedAvatarData: cachedProfileAvatarData,
            refreshAvatarData: refreshProfileAvatarData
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
    }

    var body: some View {
        effectedMapContent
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
        .task(id: sessionHealth) {
            if sessionHealth == .healthy {
                hasStartedOnlineStyle = true
            }
        }
        .task(id: passiveLocationFeedKey) {
            await refreshPassiveLocationFeed()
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
                guard !Task.isCancelled else {
                    return
                }
                refreshLiveRecordingStats()
            }
        }
        .task(id: recordingSnapshot.hasDraft) {
            if !recordingSnapshot.hasDraft {
                liveRecordingStats = nil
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
            passiveLocationFeed.stop()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                syncCompassUpdates()
                syncDisplayedSavedRecordingWithRouteDisplay()
                syncRecordingInfoEditorRestoration()
                Task {
                    await refreshPassiveLocationFeed()
                }
            } else {
                compassController.stopUpdatingHeading()
                passiveLocationFeed.stop()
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
        handleAuthorizationChange(authorizationController.authorizationStatus)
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
                completeCanvasOpen: {
                    requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: savedCanvas.drawings))
                    applyCanvasViewPresentation(
                        setDrawingCanvasVisible: onSetDrawingCanvasVisible,
                        setActivityState: onActivityStateChange
                    )
                    if shouldAutoOpenExternalPlanInfo(
                        notes: savedCanvas.notes,
                        ownerUserID: savedCanvas.cloud.ownerUserID,
                        currentUserID: currentUserID
                    ) {
                        canvasCoordinator.openSavedCanvasInfo(
                            savedCanvas,
                            prefersCompactPresentation: true
                        )
                    }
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
                completeCanvasOpen: {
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
                    author: communityCanvas.author,
                    drawingCanvasSession: drawingCanvasSession
                )
                requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: communityCanvas.drawings))
                applyCanvasViewPresentation(
                    setDrawingCanvasVisible: onSetDrawingCanvasVisible,
                    setActivityState: onActivityStateChange
                )
                onPresentSheet(nil)
                if shouldAutoOpenCommunityPlanInfo(
                    notes: communityCanvas.notes,
                    authorUserID: communityCanvas.author?.userID,
                    currentUserID: currentUserID
                ) {
                    Task { @MainActor in
                        canvasCoordinator.openCanvasInfoEditor(prefersCompactPresentation: true)
                    }
                }
                onConsumeResolvedOpenAction()
            }
            return
        }

        if case let .openCloudOnlyPlan(payload) = input.resolvedOpenAction {
            onRequestCloseDrawing {
                onClearDisplayedRoute()
                loadCloudOnlyPlanIntoSession(
                    payload: payload,
                    drawingCanvasSession: drawingCanvasSession
                )
                requestGeometryCamera(target: resolveDrawingsGeometryCameraTarget(drawings: payload.drawings))
                applyCanvasViewPresentation(
                    setDrawingCanvasVisible: onSetDrawingCanvasVisible,
                    setActivityState: onActivityStateChange
                )
                onPresentSheet(nil)
                if shouldAutoOpenExternalPlanInfo(
                    notes: payload.notes,
                    ownerUserID: payload.summary.ownerUserID,
                    currentUserID: currentUserID
                ) {
                    canvasCoordinator.openCanvasInfoEditor(prefersCompactPresentation: true)
                }
                onConsumeResolvedOpenAction()
            }
            return
        }

        if case let .openCloudActivity(payload) = input.resolvedOpenAction,
           let regionMetadata = payload.route.regionMetadata {
            onRequestCloseDrawing {
                let recording = SavedRouteRecording(
                    id: "cloud-\(payload.source.activity.activityID)",
                    name: payload.route.name,
                    savedAtEpochMilliseconds: payload.route.exportedAtEpochMilliseconds,
                    updatedAtEpochMilliseconds: payload.route.exportedAtEpochMilliseconds,
                    backingFileURL: FileManager.default.temporaryDirectory
                        .appendingPathComponent("cloud-\(payload.source.activity.activityID).gpx"),
                    regionMetadata: regionMetadata,
                    notes: payload.route.notes
                )
                let routePayload = RouteDisplayPayload(
                    recordingID: recording.id,
                    regionID: payload.regionID,
                    name: payload.route.name,
                    pointCount: payload.route.points.count,
                    startTrackingAfterDisplay: false
                )
                displayedSavedRecording = DisplayedSavedRecording(
                    recording: recording,
                    payload: routePayload,
                    recordedDurationMilliseconds: payload.route.recordedDurationMilliseconds,
                    stats: calculateRecordedRouteStats(payload.route),
                    points: payload.route.points,
                    isTransient: true,
                    cloudOnlyActivitySource: payload.source
                )
                onShowRoute(routePayload)
                onSetDisplayedRouteVisible(true)
                onSetDrawingCanvasVisible(false)
                onActivityStateChange(.default)
                requestGeometryCamera(target: resolveRecordedRouteGeometryCameraTarget(routePoints: payload.route.points))
                onPresentSheet(nil)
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
            handleRecordingSelection(savedRecording, startTrackingAfterDisplay: payload.startTrackingAfterDisplay)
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
                locationState: locationInteractionState.locationState
            )
            switch outcome {
            case .blockedNoActiveRegion:
                break
            case .requestLocationPermission:
                requestLocationPermissionOrOpenSettings()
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
        configureRecordingDEMElevationProvider()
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

    private func configureRecordingDEMElevationProvider() {
        let sourceID = isDEMQueryReady ? rasterDEMSourceID : nil
        let demQueryService = demQueryService
        recordingRuntime.captureController.setDEMElevationProvider { [weak demQueryService] location in
            guard let sourceID,
                  let demQueryService else {
                return nil
            }
            return demQueryService.elevationMeters(
                sourceID: sourceID,
                latitude: location.latitude,
                longitude: location.longitude
            )
        }
    }

    private func handleRecordingPermissionOutcome(_ outcome: RecordingPermissionPipelineOutcome) async {
        switch outcome {
        case .idle:
            break
        case .requestNotificationPermission:
            _ = await requestNotificationPermission()
            let continuation = recordingPermissionPipeline.resolveNotificationPermissionResult(
                locationPermission: locationInteractionState.locationState.permission,
                session: recordingSession,
                resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation
            )
            await handleRecordingPermissionOutcome(continuation)
        case .requestLocationPermission:
            requestLocationPermissionOrOpenSettings()
        case .openSettings:
            openAppSettings()
        case .requestAlwaysLocationPermission:
            authorizationController.requestAlwaysAuthorization()
        case let .continuePendingAction(action):
            await continuePendingRecordingAction(
                action: action,
                session: recordingSession,
                resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation,
                handleRecordingAction: { action in
                    await recordingRuntime.handleRecordingAction(action)
                }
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
        let startedAtEpochMilliseconds = Int64(Date().timeIntervalSince1970 * 1_000)
        recordingSaveStartedAtEpochMilliseconds = startedAtEpochMilliseconds
        recordingTitle = recordingRepository.buildDefaultRouteTitle(
            exportedAtEpochMilliseconds: startedAtEpochMilliseconds,
            regionName: recordingSnapshot.regionMetadata?.regionName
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
            stopRecording: {
                Task { await recordingRuntime.handleRecordingAction(.stop) }
            },
            dismissSaveDialog: { isPresentingSaveRouteDialog = false },
            dismissCancelDialog: { isPresentingRecordingCancelDialog = false },
            clearPendingPermissionAction: recordingPermissionPipeline.clearPendingAction
        )
        if trigger != .close {
            refreshSavedRecordings()
        }
    }

    private func confirmSaveRecording() {
        let savedAtEpochMilliseconds = recordingSaveStartedAtEpochMilliseconds
            ?? Int64(Date().timeIntervalSince1970 * 1_000)
        let title = recordingRepository.resolveRouteTitle(
            requestedTitle: recordingTitle,
            exportedAtEpochMilliseconds: savedAtEpochMilliseconds,
            regionName: recordingSnapshot.regionMetadata?.regionName
        )
        let fileName = recordingRepository.buildFileName(title: title)
        guard canConfirmSaveRecordedRoute(recordingSnapshot, requestedFileName: fileName) else {
            showToast("Pause before saving")
            return
        }
        do {
            let savedFileURL = try recordingRepository.saveRoute(
                userID: currentUserID,
                route: recordingSession.snapshotRoute(
                    name: title,
                    exportedAtEpochMilliseconds: savedAtEpochMilliseconds,
                    nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                    notes: ""
                ),
                requestedFileName: fileName
            )
            refreshSavedRecordings()
            onRecordingChanged()
            showToast("Saved \(savedFileURL.lastPathComponent)")
            recordingSaveStartedAtEpochMilliseconds = nil
            applyRecordingExit(.saveSuccess)
        } catch {
            showToast("Failed to save activity")
        }
    }

    private func cleanupRecordingExportDocument(_ exportDocument: ExportedRecordingDocument) {
        try? FileManager.default.removeItem(at: exportDocument.fileURL.deletingLastPathComponent())
        recordingExportDocument = nil
    }

    private func handleRecordingSelection(_ savedRecording: SavedRouteRecording, startTrackingAfterDisplay: Bool) {
        savedRouteSelectionRequestToken += 1
        let requestToken = savedRouteSelectionRequestToken
        let contextKey = currentRecordingSelectionContextKey
        Task {
            let result = await openSavedRecordingForDisplay(
                repository: recordingRepository,
                savedRecording: savedRecording,
                selectionState: recordingSelectionState,
                startTrackingAfterDisplay: startTrackingAfterDisplay
            )
            guard requestToken == savedRouteSelectionRequestToken,
                  contextKey == currentRecordingSelectionContextKey else {
                return
            }
            switch result.action {
            case let .showNow(displayed):
                displayedSavedRecording = displayed
                if startTrackingAfterDisplay {
                    canvasCoordinator.startSavedRouteLineTracking(displayed)
                }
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

    private func openCloudPlan(_ row: CloudOnlyPlanRow) async {
        do {
            try await onOpenCloudPlan(row)
            canvasCoordinator.dismissCanvasPicker()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func restoreCloudPlan(_ row: CloudOnlyPlanRow) async -> SavedCanvas? {
        do {
            let restoredCanvas = try await onRestoreCloudPlan(row)
            showToast("Plan restored")
            return restoredCanvas
        } catch {
            showToast("Failed to restore plan")
            return nil
        }
    }

    private func openCloudActivity(_ row: CloudOnlyActivityRow) async {
        do {
            try await onOpenCloudActivity(row)
        } catch {
            showToast(activityOpenFailureMessage(error))
        }
    }

    @discardableResult
    private func restoreRemoteActivity(_ row: CloudOnlyActivityRow) async -> SavedRouteRecording? {
        do {
            guard let restoredRecording = try await onRestoreRemoteActivity(row) else {
                return nil
            }
            refreshSavedRecordings()
            showToast("Activity restored")
            return restoredRecording
        } catch {
            showToast(activityRestoreFailureMessage(error))
            return nil
        }
    }

    private func handleRecordingDelete(_ savedRecording: SavedRouteRecording, deleteCloudCopy: Bool) async {
        do {
            try await onDeleteSavedRecording(savedRecording, deleteCloudCopy)
            refreshSavedRecordings()
            if displayedSavedRecording?.recording.id == savedRecording.id {
                displayedSavedRecording = nil
                onClearDisplayedRoute()
            }
        } catch {
            showToast("Failed to delete activity")
        }
    }

    private func openRecordingInfoEditor(_ savedRecording: SavedRouteRecording, fromPicker: Bool = false) {
        isRecordingInfoEditorPresentedFromPicker = fromPicker
        recordingInfoSyncState = activitySyncStateForRecording(savedRecording)
        applyRecordingInfoEditorState(
            openSavedRecordingInfoEditor(
                savedRecording: savedRecording,
                displayedSavedRoute: displayedSavedRecording
            )
        )
    }

    private var recordingInfoCloudOnlyActivitySource: CloudOnlyActivitySource? {
        guard let editor = recordingInfoEditor,
              let displayedSavedRecording,
              displayedSavedRecording.recording.id == editor.savedRecording.id else {
            return nil
        }
        return displayedSavedRecording.cloudOnlyActivitySource
    }

    private var recordingInfoSyncPresentation: LibraryActivitySyncUIState {
        buildLibraryActivitySyncUIState(source: recordingInfoCloudOnlyActivitySource == nil
            ? .local(recordingInfoSyncState)
            : .cloudOnly)
    }

    private func recordingInfoEditorView(_ editor: RecordingInfoEditorSession) -> some View {
        let syncPresentation = recordingInfoSyncPresentation
        let syncAction = recordingInfoContextualAction(
            for: editor.savedRecording,
            syncAction: syncPresentation.action
        )
        return RecordingInfoEditorView(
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
            syncChip: syncPresentation.chip,
            syncAction: syncAction,
            onLoadStats: loadRecordingInfoStats,
            onDismiss: requestRecordingInfoDismiss,
            onConfirm: confirmRecordingInfo
        )
    }

    private func recordingInfoContextualAction(
        for recording: SavedRouteRecording,
        syncAction: LibraryActivitySyncAction?
    ) -> RecordingInfoContextualAction? {
        if let source = recordingInfoCloudOnlyActivitySource {
            return RecordingInfoContextualAction(title: "Restore") {
                await restoreCloudOnlyActivity(source)
            }
        }
        return recordingInfoSyncAction(for: recording, action: syncAction)
    }

    private func restoreCloudOnlyActivity(_ source: CloudOnlyActivitySource) async {
        guard let restoredRecording = await restoreRemoteActivity(source.cloudOnlyRow) else {
            return
        }
        displayedSavedRecording = applyUpdatedRecordingInfoToDisplayedSavedRecording(
            displayedSavedRoute: displayedSavedRecording,
            originalRecordingID: "cloud-\(source.activity.activityID)",
            updatedRecording: restoredRecording
        )
        recordingInfoEditor = RecordingInfoEditorSession(savedRecording: restoredRecording)
        recordingInfoSyncState = activitySyncStateForRecording(restoredRecording)
        if let payload = displayedSavedRecording?.payload {
            onShowRoute(payload)
        }
    }

    private func recordingInfoSyncAction(
        for recording: SavedRouteRecording,
        action: LibraryActivitySyncAction?
    ) -> RecordingInfoContextualAction? {
        guard let action else { return nil }
        return RecordingInfoContextualAction(
            title: action.label,
            role: action == .disable ? .destructive : nil,
            confirmationCopy: action == .disable ? buildActivityDisableSyncDialogCopy() : nil
        ) {
            await performRecordingInfoSyncAction(action, recording: recording)
        }
    }

    private func performRecordingInfoSyncAction(_ action: LibraryActivitySyncAction, recording: SavedRouteRecording) async {
        do {
            guard try await onActivitySyncAction(action, recording) else {
                return
            }
            recordingInfoSyncState = activitySyncStateForRecording(recording)
        } catch {
            return
        }
    }

    private func applyRecordingInfoEditorState(
        _ state: (editor: RecordingInfoEditorSession, title: String, notes: String, statsState: RecordingInfoStatsState)
    ) {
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

        applyRecordingInfoEditorState(
            (
                editor: restored.editor,
                title: restored.title,
                notes: restored.notes,
                statsState: restored.statsState
            )
        )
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
        isRecordingInfoEditorPresentedFromPicker = false
        recordingInfoEditor = nil
        recordingInfoSyncState = nil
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
        if let source = displayedSavedRecording?.cloudOnlyActivitySource,
           displayedSavedRecording?.recording.id == editor.savedRecording.id {
            guard !isSavingCloudOnlyActivity else { return }
            isSavingCloudOnlyActivity = true
            Task { await saveCloudOnlyActivityInfo(source: source) }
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
            onRecordingChanged()
            dismissRecordingInfoEditor()
        } catch {
            showToast("Failed to update activity")
        }
    }

    private func saveCloudOnlyActivityInfo(source: CloudOnlyActivitySource) async {
        defer { isSavingCloudOnlyActivity = false }
        do {
            let updatedRecording = try await onSaveCloudOnlyActivity(
                source,
                recordingInfoTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                recordingInfoNotes
            )
            displayedSavedRecording = applyUpdatedRecordingInfoToDisplayedSavedRecording(
                displayedSavedRoute: displayedSavedRecording,
                originalRecordingID: "cloud-\(source.activity.activityID)",
                updatedRecording: updatedRecording
            )
            if let payload = displayedSavedRecording?.payload {
                onShowRoute(payload)
            }
            refreshSavedRecordings()
            onRecordingChanged()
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
                onRecordingChanged()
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
            onRecordingChanged()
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

    private func requestLocationPermissionOrOpenSettings() {
        if locationInteractionState.locationState.permission.canRequestAuthorization {
            authorizationController.requestWhenInUseAuthorization()
        } else {
            openAppSettings()
        }
    }

    private func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else {
            return
        }
        UIApplication.shared.open(url)
    }

    private func handleAuthorizationChange(_ status: CLAuthorizationStatus) {
        let permission = MapLocationPermissionState(authorizationStatus: status)
        syncCompassUpdates(for: permission)
        apply(
            MapLocationInteractionPolicy.resolveAuthorizationChange(
                state: locationInteractionState,
                permission: permission,
                currentCamera: currentCamera,
                nowUptimeSeconds: ProcessInfo.processInfo.systemUptime,
                activeRegionBounds: activeRegionBounds
            )
        )
        let hasPendingRecordingPermissionAction = recordingPermissionPipeline.pendingAction != nil
        if hasPendingRecordingPermissionAction, status != .notDetermined {
            Task {
                await handleRecordingPermissionOutcome(
                    recordingPermissionPipeline.resolveLocationPermissionResult(
                        locationPermission: permission,
                        session: recordingSession,
                        nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                        resolveCurrentRecordingRegionMetadata: resolveRecordingRegionMetadataForContinuation
                    )
                )
            }
        }
        if !hasPendingRecordingPermissionAction,
           !permission.isAuthorizedForBackgroundRecording,
           recordingSession.currentSnapshot().hasDraft {
            let interruptionMessage = resolveRecordingLocationPermissionInterruptionMessage(for: permission)
            Task {
                await recordingRuntime.handleRecordingAction(.pause)
                recordingSession.pause(
                    nowElapsedRealtimeMilliseconds: nowElapsedRealtimeMilliseconds(),
                    interruptionReason: .permissionLost,
                    interruptionMessage: interruptionMessage
                )
                await recordingRuntime.refreshRecordingPresentation()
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

    private func handleGeometryCameraApplied(_ requestToken: Int, _ camera: SavedMapCamera) {
        guard geometryCameraRequest?.requestToken == requestToken else {
            return
        }
        observedCamera = camera
        requestedCamera = camera
        bearingBoxCamera = camera
        geometryCameraRequest = nil
    }

    private func handleCameraIdle(_ camera: SavedMapCamera) {
        observedCamera = camera
        bearingBoxCamera = camera
        requestedCamera = camera
        drawingOverlayCameraVersion &+= 1
        syncDrawingMapInteraction()
        refreshBearingBoxElevation()

        pendingProgrammaticCamera = nil
        if let mapOpenKey = MapOpenKey(target: input.selectedTarget) {
            onSaveCamera(camera, mapOpenKey)
        }
    }

    private var passiveLocationFeedKey: String {
        let locationState = locationInteractionState.locationState
        return "\(locationState.permission.rawValue)-\(locationState.passiveLocation.isHealthy)"
    }

    private func refreshPassiveLocationFeed() async {
        guard scenePhase == .active else {
            passiveLocationFeed.stop()
            return
        }
        await passiveLocationFeed.refresh(
            permission: locationInteractionState.locationState.permission,
            passiveLocation: locationInteractionState.locationState.passiveLocation,
            onLocation: handleUserLocationChange,
            onPassiveLocationState: { passiveLocation in
                locationInteractionState = locationInteractionState.updatingLocationState(
                    locationInteractionState.locationState.updatingPassiveLocation(passiveLocation)
                )
            },
            onFailure: handleUserLocationFailure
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
            requestLocationPermissionOrOpenSettings()
        }
        if result.opensSettings {
            openAppSettings()
        }
    }

    private func currentSavedCanvasForSave() -> SavedCanvas? {
        guard let sourceID = drawingCanvasSession.currentCanvasSourceID else {
            return nil
        }
        return savedCanvases.first { $0.id == sourceID }
    }

    private func currentCanvasSaveMode() -> CanvasSaveMode {
        resolveCanvasSaveMode(
            savedCanvas: currentSavedCanvasForSave(),
            cloudOnlyPlanSource: drawingCanvasSession.currentCloudOnlyPlanSource
        )
    }

    private func currentCanvasCanCopyOrExport() -> Bool {
        if let savedCanvas = currentSavedCanvasForSave() {
            return savedCanvas.canCopyOrExportCloudDocument
        }
        return drawingCanvasSession.currentCloudOnlyPlanSource?.summary.canCopyOrExport ?? true
    }

    private func handleConfirmUnsavedCanvasSave() {
        let saveDecision = resolveCanvasCloseSaveDecision(
            currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
            currentCanvasName: drawingCanvasSession.currentCanvasName,
            savedCanvases: savedCanvases
        )

        let saveMode = currentCanvasSaveMode()
        if saveDecision.shouldOverwriteCurrent,
           drawingCanvasSession.currentCloudOnlyPlanSource == nil,
           !saveMode.requiresCopy {
            Task {
                do {
                    _ = try await onSaveActiveCanvas(
                        saveDecision.requestedName,
                        drawingCanvasSession.currentCanvasNotes,
                        drawingCanvasSession.currentCanvasSourceID,
                        .standard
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
        canvasCloseCloudOnlyPlanSaveChoice = saveMode.requiresCopy ? .createCopy : .updateCloud
        canvasCloseSyncCopyToCloud = false
        onHidePendingCanvasCloseDialog()
        isPresentingCanvasCloseSaveDialog = true
    }

    private func dismissCanvasCloseSaveDialog() {
        isPresentingCanvasCloseSaveDialog = false
        canvasCloseSaveName = ""
        canvasCloseCloudOnlyPlanSaveChoice = .updateCloud
        canvasCloseSyncCopyToCloud = false
        onDismissPendingCanvasClose()
    }

    private func confirmCanvasCloseSaveDialog() {
        let requestedName = canvasCloseSaveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedName.isEmpty else {
            return
        }

        Task {
            do {
                let intent = resolveCanvasSaveIntent(
                    savedCanvas: currentSavedCanvasForSave(),
                    cloudOnlyPlanSource: drawingCanvasSession.currentCloudOnlyPlanSource,
                    choice: canvasCloseCloudOnlyPlanSaveChoice,
                    syncCopyToCloud: canvasCloseSyncCopyToCloud
                )
                if case .createCopy = intent, !currentCanvasCanCopyOrExport() {
                    showToast("Copying and exporting are disabled for this shared plan.")
                    return
                }
                _ = try await onSaveActiveCanvas(
                    requestedName,
                    drawingCanvasSession.currentCanvasNotes,
                    resolveCanvasIDForSave(
                        currentCanvasID: drawingCanvasSession.currentCanvasSourceID,
                        currentCanvasName: drawingCanvasSession.currentCanvasName,
                        requestedName: requestedName
                    ),
                    intent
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
    let canLoadOnlineStyle: Bool
    let hasStartedOnlineStyle: Bool
    let isForeground: Bool
    let containerState: MapSceneContainerState
    let mapBridge: OfflineRegionMapBridge
    let drawingBridge: DrawingMapBridge
    let drawingCanvasState: DrawingCanvasState
    let trackedLineDrawingID: String?
    let drawingOverlayCameraVersion: Int
    let isDrawingOverlayReady: Bool
    let displayedRoutePoints: [RecordedTrackPoint]
    let isTrackingDisplayedRoute: Bool
    let activeRecordingPoints: [RecordedTrackPoint]
    let geometryCameraRequest: MapSceneGeometryCameraRequest?
    let onStyleLoaded: (String?, String?) -> Void
    let onMapViewReady: (MLNMapView) -> Void
    let onCameraChanged: (SavedMapCamera) -> Void
    let onCameraIdle: (SavedMapCamera) -> Void
    let onGeometryCameraApplied: (Int, SavedMapCamera) -> Void
    let onGesturePanBegan: () -> Void

    var body: some View {
        ZStack {
            MapSceneRenderSurface(
                state: MapSceneRenderSurfaceState(
                    input: input,
                    displayedRoutePoints: displayedRoutePoints,
                    isTrackingDisplayedRoute: isTrackingDisplayedRoute,
                    activeRecordingPoints: activeRecordingPoints,
                    geometryCameraRequest: geometryCameraRequest,
                    canLoadOnlineStyle: canLoadOnlineStyle,
                    hasStartedOnlineStyle: hasStartedOnlineStyle,
                    isForeground: isForeground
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
                onGeometryCameraApplied: onGeometryCameraApplied,
                onGesturePanBegan: onGesturePanBegan
            )

            if shouldRenderDrawingMapOverlay(
                isDrawingCanvasVisible: input.uiState.isDrawingCanvasVisible,
                isDrawingOverlayReady: isDrawingOverlayReady
            ) {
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
    let canSaveCanvas: Bool
    let canCopyOrExportCanvas: Bool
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
    let onDeleteSelectedDrawing: () -> Void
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

    private var hasWideActionAccessory: Bool {
        shouldShowBrowseSelectedDrawingPalette(
            activityState: input.uiState.activityState,
            isActionDockExpanded: actionDockState.isExpanded,
            isDrawingCanvasVisible: input.uiState.isDrawingCanvasVisible,
            selectedDrawing: selectedDrawing
        ) || shouldShowSavedRoutePalette(
            activityState: input.uiState.activityState,
            isActionDockExpanded: actionDockState.isExpanded,
            displayedSavedRoute: displayedSavedRecording
        )
    }

    private var backButtonPlacement: MapBackButtonPlacement {
        resolveMapBackButtonPlacement(
            actionDockSide: chromePlacement.actionDockSide,
            activityState: input.uiState.activityState,
            isActionDockExpanded: actionDockState.isExpanded,
            showsActionArea: chromePlacement.showsActionArea,
            hasWideActionAccessory: hasWideActionAccessory
        )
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
                        .tutorialTarget(.mapBearingBox)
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

            if backButtonPlacement == .bottomLeading {
                mapBackButton
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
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

        let actionArea = ZStack(alignment: chromePlacement.actionDockSide.actionAreaAlignment) {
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
                        isTrackingRoute: isTrackingSavedRoute(
                            recordingID: displayedSavedRecording.recording.id,
                            trackedLineTarget: trackedLineTarget
                        ),
                        showsInfo: !displayedSavedRecording.isTransient || displayedSavedRecording.cloudOnlyActivitySource != nil,
                        onInfo: onSavedRouteInfoTap,
                        onTrackRoute: onTrackSavedRouteTap,
                        onClose: onCloseSavedRouteTap
                    )
                }
            } else {
                dock
            }
        }

        if backButtonPlacement == .afterActionArea {
            HStack(alignment: .bottom, spacing: 8) {
                actionArea
                mapBackButton
            }
        } else {
            actionArea
        }
    }

    private var mapBackButton: some View {
        Button(action: onBack) {
            Image(systemName: "chevron.backward")
                .font(.title3.weight(.semibold))
                .foregroundStyle(MapChromeStyle.foreground)
                .frame(width: MapChromeLayout.utilityButtonSize, height: MapChromeLayout.utilityButtonSize)
                .background(MapChromeStyle.secondaryBackground, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back")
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
            canSave: canSaveCanvas,
            canCopyOrExport: canCopyOrExportCanvas,
            onToolSelected: { drawingCanvasState.setTool($0) },
            onColorSelected: { drawingCanvasState.setColor($0) },
            onOpenCanvasPicker: onOpenCanvasPicker,
            onOpenCanvasInfo: onOpenCanvasInfo,
            onSave: onSaveCanvas,
            onExport: onExportCanvas,
            onUndo: onUndoCanvas,
            onRedo: onRedoCanvas,
            onDeleteSelectedDrawing: onDeleteSelectedDrawing,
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
