import CoreLocation
import SwiftUI
import UserNotifications

struct MapScreenView: View {
    let input: MapSceneInput
    let selectedOnlineRegion: NavRegion?
    let currentUserID: String
    let rootAvailableRegion: NavRegion?
    let offlineRegions: [OfflineRegionListItem]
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
    let onOpenOnlineRegion: (NavRegion) -> Void
    let onOpenOfflineRegion: (OfflineRegionListItem) -> Void
    let onShowRoute: (RouteDisplayPayload) -> Void
    let onClearDisplayedRoute: () -> Void
    let onQueuePendingRouteDisplay: (PendingRouteDisplayRequest) -> Void
    let onConsumeResolvedOpenAction: () -> Void
    let onStyleLoaded: (String?, String?) -> Void

    @Environment(\.scenePhase) private var scenePhase

    private let recordingRepository = RecordingGPXRepository()

    @State private var recordingRuntime = RecordingRuntime.shared
    @State private var authorizationController = MapLocationAuthorizationController()
    @State private var locationInteractionState = MapLocationInteractionState()
    @State private var observedCamera: SavedMapCamera?
    @State private var requestedCamera: SavedMapCamera?
    @State private var pendingProgrammaticCamera: SavedMapCamera?
    @State private var bearingBoxCamera: SavedMapCamera?
    @State private var toastMessage: String?
    @State private var offlineRegionSelection = OfflineRegionSelectionDraft()
    @State private var offlineRegionMapBridge = OfflineRegionMapBridge()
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
    @State private var recordingExportRequest: SavedRouteRecording?
    @State private var savedRouteSelectionRequestToken = 0
    @State private var recordingClockTick = 0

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
            isRecordingStarted: shouldShowRecordingStatusIndicator(recordingSnapshot),
            isRecordingPaused: recordingSnapshot.status == .paused && recordingSnapshot.hasStartedRecording,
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

    var body: some View {
        ZStack {
            MapScreenSurfaceView(
                input: liveInput,
                containerState: containerState,
                mapBridge: offlineRegionMapBridge,
                displayedRoutePoints: input.uiState.isDisplayedRouteVisible ? (displayedSavedRecording?.points ?? []) : [],
                activeRecordingPoints: input.uiState.activityState == .record ? recordingSnapshot.points : [],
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
                recordingSnapshot: recordingSnapshot,
                displayedSavedRecording: displayedSavedRecording,
                recordedDurationMilliseconds: recordedDurationMilliseconds,
                recordingStats: recordingStats,
                toastMessage: toastMessage,
                onBack: onBack,
                onPresentSheet: onPresentSheet,
                onDownloadRegionTap: beginOfflineRegionSelection,
                onLocationTap: handleLocationButtonTap,
                onRecordTap: handleRecordTap,
                onRecordingsTap: { onPresentSheet(.recordingPicker) },
                onRecordingStatusTap: handleRecordingStatusChipTap,
                onStartOrResumeRecording: handleStartOrResumeRecording,
                onPauseRecording: { recordingCaptureController.pause() },
                onCancelRecording: handleCancelRecording,
                onSaveRecording: handleSaveRecordingTap,
                onCloseRecording: handleCloseRecording,
                onSavedRouteInfoTap: {
                    guard let displayedSavedRecording else {
                        return
                    }
                    openRecordingInfoEditor(displayedSavedRecording.recording)
                },
                onTrackSavedRouteTap: {
                    guard let displayedSavedRecording else {
                        return
                    }
                    handleRecordingSelection(displayedSavedRecording.recording, startTrackingOnDisplay: true)
                },
                onCloseSavedRouteTap: {
                    displayedSavedRecording = nil
                    onClearDisplayedRoute()
                },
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
        .sheet(isPresented: isShowingRecordingPicker) {
            RecordingPickerSheetView(
                recordings: savedRecordings,
                regionName: recordingRegionLabel,
                onDismiss: { onPresentSheet(nil) },
                onImport: { isPresentingRecordingImport = true },
                onOpen: { handleRecordingSelection($0, startTrackingOnDisplay: false) },
                onTrack: { handleRecordingSelection($0, startTrackingOnDisplay: true) },
                onExport: { recordingExportRequest = $0 },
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
        .sheet(item: $recordingExportRequest) { recording in
            RecordingExportDocumentPicker(
                sourceURL: recording.backingFileURL,
                onComplete: {
                    recordingExportRequest = nil
                    showToast("Exported \(recording.backingFileURL.lastPathComponent)")
                },
                onCancel: { recordingExportRequest = nil }
            )
            .ignoresSafeArea()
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
        .task {
            configureLocationStateIfNeeded()
            syncOfflineRegionSelectionMode()
            refreshRecordingPresentation()
            await handleResolvedOpenActionIfNeeded()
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
            syncDisplayedSavedRecordingWithRouteDisplay()
        }
        .task(id: input.resolvedOpenAction) {
            await handleResolvedOpenActionIfNeeded()
        }
        .onDisappear {
            authorizationController.onStatusChange = nil
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else {
                return
            }
            syncDisplayedSavedRecordingWithRouteDisplay()
        }
        .onChange(of: input.selectedTarget) { _, _ in
            resetCameraStateForNewMapInput()
            if !isSelectingOfflineRegion {
                dismissOfflineRegionSelectionIfNeeded()
            }
            syncOfflineRegionSelectionMode()
            refreshRecordingPresentation()
        }
        .onChange(of: input.regionNavigationNonce) { _, _ in
            resetCameraStateForNewMapInput()
            refreshRecordingPresentation()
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
        syncRecordingLocationContext(hasLocationPermission: seededPermission.isAuthorized)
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
    }

    private func syncDisplayedSavedRecordingWithRouteDisplay() {
        switch resolveDisplayedSavedRecordingSyncAction(
            routeDisplay: input.routeDisplay.displayedRoute,
            currentDisplayedSavedRecording: displayedSavedRecording
        ) {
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
    }

    private func handleResolvedOpenActionIfNeeded() async {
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

    private func importRecording(_ sourceURL: URL) {
        isPresentingRecordingImport = false
        let startedSecurityScopedAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if startedSecurityScopedAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let imported = try recordingRepository.importRouteData(
                userID: currentUserID,
                sourceData: Data(contentsOf: sourceURL),
                fileDisplayName: sourceURL.lastPathComponent,
                availableRegionsRoot: rootAvailableRegion
            )
            refreshSavedRecordings()
            if imported.usedFallbackRegionMetadata {
                showToast("Imported activity using inferred region")
            }
            handleRecordingSelection(imported.recording, startTrackingOnDisplay: false)
        } catch RecordingGPXRepositoryError.noAvailableRegionContainsRoute {
            showToast("No available region contains route")
        } catch RecordingGPXRepositoryError.noValidTrackPoints {
            showToast("GPX file does not contain valid track points")
        } catch RecordingGPXRepositoryError.invalidGPXFile {
            showToast("Invalid GPX file")
        } catch {
            showToast("Failed to import activity")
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
    let displayedRoutePoints: [RecordedTrackPoint]
    let activeRecordingPoints: [RecordedTrackPoint]
    let onStyleLoaded: (String?, String?) -> Void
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
                    activeRecordingPoints: activeRecordingPoints
                ),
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
    let recordingSnapshot: RecordingSessionSnapshot
    let displayedSavedRecording: DisplayedSavedRecording?
    let recordedDurationMilliseconds: Int64?
    let recordingStats: RecordedRouteStats?
    let toastMessage: String?
    let onBack: () -> Void
    let onPresentSheet: (MapSceneSheet?) -> Void
    let onDownloadRegionTap: () -> Void
    let onLocationTap: () -> Void
    let onRecordTap: () -> Void
    let onRecordingsTap: () -> Void
    let onRecordingStatusTap: () -> Void
    let onStartOrResumeRecording: () -> Void
    let onPauseRecording: () -> Void
    let onCancelRecording: () -> Void
    let onSaveRecording: () -> Void
    let onCloseRecording: () -> Void
    let onSavedRouteInfoTap: () -> Void
    let onTrackSavedRouteTap: () -> Void
    let onCloseSavedRouteTap: () -> Void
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
            isBearingBoxExpanded = input.bearingBoxState.isExpanded
            isActionDockExpanded = input.isActionDockExpanded
            isOverlayVisible = input.uiState.isDrawingCanvasVisible || (input.routeDisplay.displayedRoute != nil && input.uiState.isDisplayedRouteVisible)
            isLineTrackingActive = input.isLineTrackingActive
            lineTrackingDisplay = input.lineTrackingDisplay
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
            onRecordingsTap: onRecordingsTap,
            onRecordTap: onRecordTap,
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

        if input.uiState.activityState == .record && !actionDockState.isExpanded {
            HStack(alignment: .bottom, spacing: 8) {
                if actionDockState.side == .bottomLeft {
                    dock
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
                } else {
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
                    dock
                }
            }
        } else if shouldShowSavedRoutePalette(
            activityState: input.uiState.activityState,
            isActionDockExpanded: actionDockState.isExpanded,
            displayedSavedRoute: displayedSavedRecording
        ), let displayedSavedRecording {
            HStack(alignment: .bottom, spacing: 8) {
                if actionDockState.side == .bottomLeft {
                    dock
                    SavedRoutePaletteView(
                        displayedSavedRoute: displayedSavedRecording,
                        onInfo: onSavedRouteInfoTap,
                        onTrackRoute: onTrackSavedRouteTap,
                        onClose: onCloseSavedRouteTap
                    )
                } else {
                    SavedRoutePaletteView(
                        displayedSavedRoute: displayedSavedRecording,
                        onInfo: onSavedRouteInfoTap,
                        onTrackRoute: onTrackSavedRouteTap,
                        onClose: onCloseSavedRouteTap
                    )
                    dock
                }
            }
        } else {
            dock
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
