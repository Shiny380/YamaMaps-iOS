import Foundation
import Observation

func shouldAutoOpenExternalPlanInfo(
    notes: String,
    ownerUserID: String?,
    currentUserID: String?
) -> Bool {
    guard !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          let ownerUserID = ownerUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
          !ownerUserID.isEmpty,
          let currentUserID = currentUserID?.trimmingCharacters(in: .whitespacesAndNewlines),
          !currentUserID.isEmpty else {
        return false
    }
    return ownerUserID != currentUserID
}

@MainActor
@Observable
final class MapScreenCanvasCoordinator {
    struct Dependencies {
        let drawingCanvasSession: DrawingCanvasSessionState
        let recordingRepository: RecordingGPXRepository
        let onBeginDrawing: () -> Void
        let onRequestCloseDrawing: (@escaping @MainActor @Sendable () -> Void) -> Void
        let onLoadSavedCanvas: (SavedCanvas) -> Void
        let onDeleteSavedCanvas: (SavedCanvas, Bool) async throws -> Void
        let onSaveActiveCanvas: (_ name: String, _ notes: String?, _ overwriteCanvasID: String?, _ intent: CanvasSaveIntent) async throws -> SavedCanvas?
        var onCreateCanvasCopy: (SavedCanvas, String, Bool) async throws -> SavedCanvas = { _, _, _ in
            throw SavedCanvasManagementUnavailableError()
        }
        var onRefreshPlanSharing: () async -> Void = {}
        let onApplyDraftCanvasInfo: (_ title: String, _ notes: String) -> Void
        let onUpdateSavedCanvasInfo: (_ savedCanvas: SavedCanvas, _ title: String, _ notes: String) async throws -> SavedCanvas
        let onManagedSavedCanvas: (SavedCanvas) -> Void
        let managementActions: SavedCanvasManagementActions
        let planRegionResolver: PlanRegionResolver
        let onImportGeoJSONCanvas: (ImportedCanvasPayload) throws -> SavedCanvas
        let onOpenRegionByID: (String) -> RegionOpenByIDResult
        let onClearDisplayedRoute: () -> Void
        let onActivityStateChange: (MapActivityState) -> Void
        var onPresentCanvasView: () -> Void = {}
    }

    struct Context {
        var selectedTargetRegionID: String?
        var activeRegionName: String?
        var savedCanvases: [SavedCanvas] = []
        var savedRecordings: [SavedRouteRecording] = []
        var displayedSavedRecording: DisplayedSavedRecording?
        var recordingRegionID: String?
    }

    struct PresentationState {
        var isPresentingCanvasPicker = false
        var isPresentingCanvasImport = false
        var isPresentingCanvasSaveDialog = false
        var canvasSaveName = ""
        var cloudOnlyPlanSaveChoice: CloudOnlyPlanSaveChoice = .updateCloud
        var syncCopyToCloud = false
        var infoEditor = CanvasInfoEditorState()
        var syncConflict: CanvasSyncConflictState?
        var export = CanvasExportState()
    }

    struct CanvasSyncConflictState {
        let canvas: SavedCanvas
        let prompt: GeoJSONSyncConflictPrompt
    }

    struct CanvasInfoEditorState {
        var isPresenting = false
        var target: CanvasInfoEditorTarget?
        var title = ""
        var notes = ""
        var isEditable = true
        var prefersCompactPresentation = false

        mutating func openDraft(
            currentCanvasName: String?,
            currentCanvasNotes: String,
            isEditable: Bool = true,
            prefersCompactPresentation: Bool = false
        ) {
            target = .draft
            title = currentCanvasName ?? ""
            notes = currentCanvasNotes
            self.isEditable = isEditable
            self.prefersCompactPresentation = prefersCompactPresentation
            isPresenting = true
        }

        mutating func openSavedCanvas(
            _ savedCanvas: SavedCanvas,
            isEditable: Bool = true,
            prefersCompactPresentation: Bool = false
        ) {
            target = .savedCanvas(savedCanvas)
            title = savedCanvas.name
            notes = savedCanvas.notes
            self.isEditable = isEditable
            self.prefersCompactPresentation = prefersCompactPresentation
            isPresenting = true
        }

        mutating func dismiss() {
            isPresenting = false
            target = nil
            title = ""
            notes = ""
            isEditable = true
            prefersCompactPresentation = false
        }
    }

    struct CanvasExportState {
        var context: CanvasExportContext?
        var scope: ExportScope = .entireCanvas
        var format: DrawingExportFormat = .geoJSON
        var fileName = ""
        var document: ExportedCanvasDocument?

        mutating func present(
            context: CanvasExportContext,
            preferredScope: ExportScope
        ) {
            let initialScope = resolveInitialExportScope(
                availableScopes: context.availableScopes,
                preferredScope: preferredScope,
                hasSelectedDrawing: context.hasSelectedDrawing
            )
            let initialFormat = context.availableFormats(for: initialScope).first ?? .geoJSON
            self.context = context
            scope = initialScope
            format = initialFormat
            syncFileName()
        }

        mutating func dismissDialog() {
            context = nil
        }

        mutating func syncFileName() {
            guard let context else {
                return
            }
            fileName = buildDrawingExportFileName(
                regionID: context.metadata.regionID,
                canvasName: context.metadata.canvasName,
                selectedDrawingID: context.selectedDrawingID,
                scope: scope,
                format: format
            )
        }

        func buildDocument(using recordingRepository: RecordingGPXRepository) throws -> ExportedCanvasDocument {
            guard let context else {
                throw GeoJSONExportError.selectedDrawingUnavailable
            }

            return try buildCanvasExportDocument(
                context: context,
                scope: scope,
                format: format,
                fileName: fileName,
                recordingRepository: recordingRepository
            )
        }
    }

    struct TrackingState {
        var drawingStatsSheetState: DrawingStatsSheetState?
        var selectedPoiDistanceDisplay: String?
        var trackedLineTarget: TrackedLineTarget?
        var trackedLineDistances: LineTrackingResult?

        mutating func clearTracking() {
            trackedLineTarget = nil
            trackedLineDistances = nil
        }

        mutating func startTracking(_ target: TrackedLineTarget) {
            trackedLineTarget = target
            trackedLineDistances = nil
        }

        mutating func applyLineTrackingResolution(_ resolution: LineTrackingEffectResolution) {
            trackedLineTarget = resolution.trackedLineTarget
            trackedLineDistances = resolution.trackedLineDistances
        }
    }

    let dependencies: Dependencies

    var onShowToast: (String) -> Void = { _ in }
    var onShowFollowupToast: (String) -> Void = { _ in }
    var onRequestGeometryCameraForDrawings: ([MapDrawing]) -> Void = { _ in }
    var context = Context()
    var presentationState = PresentationState()
    var trackingState = TrackingState()

    init(dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    var drawingCanvasState: DrawingCanvasState {
        dependencies.drawingCanvasSession.canvasState
    }

    func updateContext(_ context: Context) {
        self.context = context
        syncCanvasInfoEditorRestoration()
        syncDrawingStatsRestoration()
    }

    func selectedDrawing() -> MapDrawing? {
        guard let selectedDrawingID = drawingCanvasState.selectedDrawingID else {
            return nil
        }
        return drawingCanvasState.drawings.first { $0.id == selectedDrawingID }
    }

    func resolvedTrackedLineDrawing() -> MapDrawing? {
        resolveTrackedLineDrawing(
            drawings: drawingCanvasState.drawings,
            trackedLineTarget: trackingState.trackedLineTarget,
            activeRecordingRegionID: context.recordingRegionID,
            availableSavedRouteRecordingIDs: Set(
                context.savedRecordings.map(\.id)
                    + (context.displayedSavedRecording.map { [$0.recording.id] } ?? [])
            )
        )
    }

    func trackedLineDrawingID() -> String? {
        resolvedTrackedLineDrawing()?.id
    }

    func lineTrackingEffectKey(currentLocation: MapCurrentLocation?) -> LineTrackingEffectKey {
        LineTrackingEffectKey(
            trackedLineTarget: trackingState.trackedLineTarget,
            trackedLineDrawing: resolvedTrackedLineDrawing(),
            currentLocation: currentLocation
        )
    }

    func lineTrackingDisplay() -> String? {
        guard trackingState.trackedLineTarget != nil else {
            return nil
        }
        return formatLineTrackingDisplay(result: trackingState.trackedLineDistances, drawing: resolvedTrackedLineDrawing())
    }

    func isLineTrackingActive() -> Bool {
        trackingState.trackedLineTarget != nil
    }

    func isTrackingDisplayedSavedRoute() -> Bool {
        guard let displayedSavedRecording = context.displayedSavedRecording else {
            return false
        }
        return isTrackingSavedRoute(
            recordingID: displayedSavedRecording.recording.id,
            trackedLineTarget: trackingState.trackedLineTarget
        )
    }

    func currentCanvasSourceID() -> String? {
        dependencies.drawingCanvasSession.currentCanvasSourceID
    }

    func hasCurrentDraftCanvas() -> Bool {
        guard let selectedTargetRegionID = context.selectedTargetRegionID,
              let draft = dependencies.drawingCanvasSession.draft(forRegionID: selectedTargetRegionID) else {
            return false
        }
        return !draft.drawings.isEmpty || draft.sourceCanvasID != nil
    }

    func openCanvasPicker() {
        presentationState.isPresentingCanvasPicker = true
    }

    func dismissCanvasPicker() {
        presentationState.isPresentingCanvasPicker = false
    }

    func openCanvasImportPicker() {
        presentationState.isPresentingCanvasPicker = false
        presentationState.isPresentingCanvasImport = true
    }

    func dismissCanvasImportPicker() {
        presentationState.isPresentingCanvasImport = false
    }

    func openCanvasSaveDialog() {
        presentationState.canvasSaveName = dependencies.drawingCanvasSession.currentCanvasName ?? ""
        presentationState.cloudOnlyPlanSaveChoice = canvasSaveMode.requiresCopy ? .createCopy : .updateCloud
        presentationState.syncCopyToCloud = false
        presentationState.isPresentingCanvasSaveDialog = true
    }

    var canvasSaveMode: CanvasSaveMode {
        resolveCanvasSaveMode(
            savedCanvas: currentSavedCanvas(),
            cloudOnlyPlanSource: dependencies.drawingCanvasSession.currentCloudOnlyPlanSource
        )
    }

    var canCopyOrExportCurrentCanvas: Bool {
        if let savedCanvas = currentSavedCanvas() {
            return savedCanvas.canCopyOrExportCloudDocument
        }
        return dependencies.drawingCanvasSession.currentCloudOnlyPlanSource?.summary.canCopyOrExport ?? true
    }

    var canSaveCurrentCanvas: Bool {
        !canvasSaveMode.requiresCopy || canCopyOrExportCurrentCanvas
    }

    func dismissCanvasSaveDialog() {
        presentationState.isPresentingCanvasSaveDialog = false
    }

    func confirmCanvasSave() {
        let requestedName = presentationState.canvasSaveName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedName.isEmpty else {
            return
        }
        Task {
            do {
                let intent = resolveCanvasSaveIntent(
                    savedCanvas: currentSavedCanvas(),
                    cloudOnlyPlanSource: dependencies.drawingCanvasSession.currentCloudOnlyPlanSource,
                    choice: presentationState.cloudOnlyPlanSaveChoice,
                    syncCopyToCloud: presentationState.syncCopyToCloud
                )
                if case .createCopy = intent, !canCopyOrExportCurrentCanvas {
                    onShowToast("Copying and exporting are disabled for this shared plan.")
                    return
                }
                _ = try await dependencies.onSaveActiveCanvas(
                    requestedName,
                    dependencies.drawingCanvasSession.currentCanvasNotes,
                    dependencies.drawingCanvasSession.currentCanvasSourceID,
                    intent
                )
                presentationState.isPresentingCanvasSaveDialog = false
                onShowToast("Saved plan")
            } catch {
                onShowToast("Failed to save plan")
            }
        }
    }

    func openCanvasInfoEditor(prefersCompactPresentation: Bool = false) {
        if let savedCanvas = currentSavedCanvas() {
            presentationState.infoEditor.openSavedCanvas(
                savedCanvas,
                isEditable: savedCanvas.canEditCloudDocument,
                prefersCompactPresentation: prefersCompactPresentation
            )
        } else {
            presentationState.infoEditor.openDraft(
                currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
                currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
                isEditable: currentCanvasInfoIsEditable(),
                prefersCompactPresentation: prefersCompactPresentation
            )
        }
    }

    func openCanvasInfoFromMap() {
        presentationState.infoEditor.openDraft(
            currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
            currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            isEditable: currentCanvasInfoIsEditable()
        )
    }

    private func currentCanvasInfoIsEditable() -> Bool {
        currentSavedCanvas()?.canEditCloudDocument
            ?? dependencies.drawingCanvasSession.currentCloudOnlyPlanSource?.summary.permission.canEditDocument
            ?? true
    }

    private func currentSavedCanvas() -> SavedCanvas? {
        guard let canvasID = dependencies.drawingCanvasSession.currentCanvasSourceID else {
            return nil
        }
        return context.savedCanvases.first { $0.id == canvasID }
    }

    func replaceCurrentCloudOnlyPlan(with savedCanvas: SavedCanvas) {
        dependencies.onLoadSavedCanvas(savedCanvas)
        if let index = context.savedCanvases.firstIndex(where: { $0.id == savedCanvas.id }) {
            context.savedCanvases[index] = savedCanvas
        } else {
            context.savedCanvases.append(savedCanvas)
        }
        presentationState.infoEditor.target = .savedCanvas(savedCanvas)
        presentationState.infoEditor.isEditable = savedCanvas.canEditCloudDocument
        presentationState.infoEditor.isPresenting = true
    }

    func syncCanvasInfoEditorRestoration() {
        let previousTarget = presentationState.infoEditor.target
        let previousTitle = presentationState.infoEditor.title
        let previousNotes = presentationState.infoEditor.notes

        guard let restored = restoreCanvasInfoEditor(
            restoreState: makeCanvasInfoEditorRestoreState(
                target: previousTarget,
                title: previousTitle,
                notes: previousNotes,
                isEditable: presentationState.infoEditor.isEditable
            ),
            savedCanvases: context.savedCanvases
        ) else {
            if presentationState.infoEditor.target != nil {
                presentationState.infoEditor.dismiss()
            }
            return
        }

        let rebasedDraft: CanvasInfoDraftValues? = {
            guard case let .savedCanvas(previousCanvas)? = previousTarget,
                  case let .savedCanvas(updatedCanvas) = restored.target,
                  previousCanvas.id == updatedCanvas.id else {
                return nil
            }
            return rebaseSavedCanvasInfoDraft(
                previousCanvas: previousCanvas,
                updatedCanvas: updatedCanvas,
                title: previousTitle,
                notes: previousNotes
            )
        }()

        presentationState.infoEditor.isPresenting = true
        presentationState.infoEditor.target = restored.target
        presentationState.infoEditor.title = rebasedDraft?.title ?? restored.title
        presentationState.infoEditor.notes = rebasedDraft?.notes ?? restored.notes
        presentationState.infoEditor.isEditable = restored.isEditable
    }

    func canConfirmCurrentCanvasInfo() -> Bool {
        canConfirmCanvasInfo(
            target: presentationState.infoEditor.target,
            title: presentationState.infoEditor.title
        )
    }

    func currentCanvasInfoSheetCanvas() -> SavedCanvas {
        if let savedCanvas = currentSavedCanvas() {
            return savedCanvas
        }
        let sourceID = dependencies.drawingCanvasSession.currentCloudOnlyPlanSource?.summary.documentID
        return SavedCanvas(
            id: sourceID.map { "cloud-\($0)" } ?? "draft-canvas",
            userID: "",
            regionID: context.selectedTargetRegionID ?? "",
            info: CanvasInfo(
                title: dependencies.drawingCanvasSession.currentCanvasName ?? "",
                notes: dependencies.drawingCanvasSession.currentCanvasNotes
            ),
            createdAtEpochMilliseconds: 0,
            updatedAtEpochMilliseconds: 0,
            drawings: drawingCanvasState.snapshotDrawings()
        )
    }

    func cloudOnlyPlanInfoSource() -> CloudOnlyPlanSource? {
        guard currentSavedCanvas() == nil else { return nil }
        return dependencies.drawingCanvasSession.currentCloudOnlyPlanSource
    }

    func sharingContext(currentUserID: String) -> GeoJSONDocumentSharingContext? {
        if let savedCanvas = currentSavedCanvas(),
           let documentID = savedCanvas.cloud.cloudDocumentID,
           !savedCanvas.isLinkOnlyCloudAccess {
            return GeoJSONDocumentSharingContext(
                documentID: documentID,
                ownerUserID: savedCanvas.cloud.ownerUserID ?? savedCanvas.userID,
                permission: savedCanvas.effectiveCloudPermission,
                currentUserID: currentUserID,
                restrictions: savedCanvas.cloud.restrictions
            )
        }
        guard let summary = cloudOnlyPlanInfoSource()?.summary else {
            return nil
        }
        return GeoJSONDocumentSharingContext(
            documentID: summary.documentID,
            ownerUserID: summary.ownerUserID,
            permission: summary.permission,
            currentUserID: currentUserID,
            restrictions: summary.restrictions
        )
    }

    func createSavedCanvasCopy(
        _ source: SavedCanvas,
        name: String,
        enableSync: Bool
    ) {
        guard source.canCopyOrExportCloudDocument else {
            onShowToast("Copying and exporting are disabled for this shared plan.")
            return
        }
        Task {
            do {
                let copy = try await dependencies.onCreateCanvasCopy(source, name, enableSync)
                if !context.savedCanvases.contains(where: { $0.id == copy.id }) {
                    context.savedCanvases.append(copy)
                }
                onShowToast("Plan copy created.")
            } catch {
                onShowToast(
                    resolveSavedCanvasActionErrorMessage(
                        error,
                        fallback: "Couldn't create a copy right now."
                    )
                )
            }
        }
    }

    func saveCloudOnlySharedPlanCopy() async {
        do {
            guard let cloudOnlySource = cloudOnlyPlanInfoSource() else {
                return
            }
            guard cloudOnlySource.summary.canCopyOrExport else {
                onShowToast("Copying and exporting are disabled for this shared plan.")
                return
            }
            let saved = try await dependencies.onSaveActiveCanvas(
                presentationState.infoEditor.title,
                presentationState.infoEditor.notes,
                nil,
                .createCopy(syncToCloud: false)
            )
            if let saved {
                replaceCurrentCloudOnlyPlan(with: saved)
                onShowToast("Saved a copy.")
            }
        } catch {
            onShowToast("Couldn't save a copy right now.")
        }
    }

    func handleLeftSharedPlan(_ targetCanvas: SavedCanvas? = nil) async {
        let savedCanvas = targetCanvas ?? currentSavedCanvas()
        if let savedCanvas {
            try? await dependencies.onDeleteSavedCanvas(savedCanvas, false)
        }
        dismissCanvasInfoEditor()
        await dependencies.onRefreshPlanSharing()
        onShowToast("Left shared plan.")
    }

    func canvasInfoCloudUnavailableMessage() -> String? {
        guard currentSavedCanvas() == nil else { return nil }
        if cloudOnlyPlanInfoSource() != nil {
            return "Restore this plan locally to manage cloud sync."
        }
        return "Save this plan to manage cloud sync."
    }

    func canvasInfoPublishUnavailableMessage() -> String? {
        guard currentSavedCanvas() == nil else { return nil }
        return "Save and sync this plan privately before publishing."
    }

    func isCurrentCommunityPublishedPlan() -> Bool {
        currentSavedCanvas() == nil &&
            dependencies.drawingCanvasSession.currentCloudOnlyPlanSource == nil &&
            dependencies.drawingCanvasSession.currentCanvasBaseline.kind == .published
    }

    func currentCommunityPublishedAuthor() -> GeoJSONPublishedAuthor? {
        guard isCurrentCommunityPublishedPlan() else {
            return nil
        }
        return dependencies.drawingCanvasSession.currentCommunityPublishedAuthor
    }

    func currentCanvasInfoStats() -> [CanvasInfoStatItem] {
        switch presentationState.infoEditor.target {
        case .draft:
            buildCanvasInfoStats(drawings: drawingCanvasState.drawings)
        case let .savedCanvas(savedCanvas):
            buildCanvasInfoStats(drawings: savedCanvas.drawings)
        case nil:
            []
        }
    }

    func applyManagedCanvas(_ savedCanvas: SavedCanvas) {
        dependencies.onManagedSavedCanvas(savedCanvas)
        if let index = context.savedCanvases.firstIndex(where: { $0.id == savedCanvas.id }) {
            context.savedCanvases[index] = savedCanvas
        }
        if case let .savedCanvas(currentCanvas)? = presentationState.infoEditor.target,
           currentCanvas.id == savedCanvas.id {
            let rebasedDraft = rebaseSavedCanvasInfoDraft(
                previousCanvas: currentCanvas,
                updatedCanvas: savedCanvas,
                title: presentationState.infoEditor.title,
                notes: presentationState.infoEditor.notes
            )
            presentationState.infoEditor.target = .savedCanvas(savedCanvas)
            presentationState.infoEditor.title = rebasedDraft.title
            presentationState.infoEditor.notes = rebasedDraft.notes
        }
    }

    func enableCanvasSync(_ savedCanvas: SavedCanvas) async -> SavedCanvas? {
        do {
            let updated = try await dependencies.managementActions.enableSync(savedCanvas)
            applyManagedCanvas(updated)
            onShowToast(buildLibraryEnableSyncSuccessMessage(canvas: savedCanvas))
            return updated
        } catch {
            onShowToast(resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't enable sync right now."))
            return nil
        }
    }

    func disableCanvasSync(_ savedCanvas: SavedCanvas) async -> SavedCanvas? {
        do {
            let updated = try await dependencies.managementActions.disableSync(savedCanvas)
            applyManagedCanvas(updated)
            onShowToast(buildLibraryDisableSyncSuccessMessage(canvas: savedCanvas))
            return updated
        } catch {
            onShowToast(resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't disable sync right now."))
            return nil
        }
    }

    func retryCanvasSync(_ savedCanvas: SavedCanvas) async -> SavedCanvas? {
        do {
            let updated = try await dependencies.managementActions.retrySync(savedCanvas)
            applyManagedCanvas(updated)
            onShowToast(buildLibraryRetrySyncSuccessMessage())
            return updated
        } catch {
            onShowToast(resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't sync this plan right now."))
            return nil
        }
    }

    func requestCanvasSyncConflictResolution(_ savedCanvas: SavedCanvas) {
        if savedCanvas.cloud.syncStatus == .outOfDate {
            Task {
                if await applyAvailableUpdate(savedCanvas) != nil {
                    onShowToast(buildLibraryConflictResolutionSuccessMessage(action: .syncLocal))
                }
            }
            return
        }

        guard let prompt = buildLibraryCanvasSyncUIState(canvas: savedCanvas).conflictPrompt else {
            return
        }
        presentationState.syncConflict = CanvasSyncConflictState(canvas: savedCanvas, prompt: prompt)
    }

    private func applyAvailableUpdate(_ savedCanvas: SavedCanvas) async -> SavedCanvas? {
        do {
            let updated = try await dependencies.managementActions.resolveSyncConflict(
                savedCanvas,
                .syncLocal
            )
            applyManagedCanvas(updated)

            guard updated.cloud.syncStatus == .clean else {
                onShowToast(
                    updated.cloud.syncStatus == .conflict
                        ? "This plan changed locally and in the cloud. Review the conflict before syncing."
                        : "Couldn't update this plan. Review its sync status and try again."
                )
                return nil
            }

            return updated
        } catch {
            onShowToast(
                resolveSavedCanvasActionErrorMessage(
                    error,
                    fallback: "Couldn't update this plan. Check your connection and try again."
                )
            )
            return nil
        }
    }

    func resolveCanvasSyncConflict(_ action: GeoJSONSyncConflictAction) {
        guard let conflict = presentationState.syncConflict else {
            return
        }
        presentationState.syncConflict = nil
        Task {
            do {
                let updated = try await dependencies.managementActions.resolveSyncConflict(conflict.canvas, action)
                applyManagedCanvas(updated)
                onShowToast(buildLibraryConflictResolutionSuccessMessage(action: action))
            } catch {
                onShowToast(resolveSavedCanvasActionErrorMessage(error, fallback: "Couldn't resolve sync right now."))
            }
        }
    }

    func refreshCanvasPublishState(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let updated = try await dependencies.managementActions.refreshPublishState(savedCanvas)
        applyManagedCanvas(updated)
        return updated
    }

    func publishCanvas(_ savedCanvas: SavedCanvas, request: GeoJSONPublishUpsertRequest) async throws -> SavedCanvas {
        let updated = try await dependencies.managementActions.publish(savedCanvas, request)
        applyManagedCanvas(updated)
        return updated
    }

    func patchCanvasPublishMetadata(_ savedCanvas: SavedCanvas, request: GeoJSONPublishMetadataPatchRequest) async throws -> SavedCanvas {
        let updated = try await dependencies.managementActions.patchPublishMetadata(savedCanvas, request)
        applyManagedCanvas(updated)
        return updated
    }

    func rebuildCanvasPublishedSnapshot(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let updated = try await dependencies.managementActions.rebuildPublishedSnapshot(savedCanvas)
        applyManagedCanvas(updated)
        return updated
    }

    func unpublishCanvas(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let updated = try await dependencies.managementActions.unpublish(savedCanvas)
        applyManagedCanvas(updated)
        return updated
    }

    func currentCanvasInfoHasChanges() -> Bool {
        guard presentationState.infoEditor.isEditable else {
            return false
        }
        return hasCanvasInfoChanges(
            target: presentationState.infoEditor.target,
            currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
            currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            title: presentationState.infoEditor.title,
            notes: presentationState.infoEditor.notes
        )
    }

    func currentCanvasInfoConfirmLabel() -> String {
        canvasInfoConfirmLabel(
            target: presentationState.infoEditor.target,
            currentCanvasName: dependencies.drawingCanvasSession.currentCanvasName,
            currentCanvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            title: presentationState.infoEditor.title,
            notes: presentationState.infoEditor.notes
        )
    }

    func applyCurrentCanvasInfo() async throws {
        guard canConfirmCurrentCanvasInfo(), currentCanvasInfoHasChanges() else {
            return
        }

        switch presentationState.infoEditor.target {
        case .draft:
            dependencies.onApplyDraftCanvasInfo(
                presentationState.infoEditor.title,
                presentationState.infoEditor.notes
            )
        case let .savedCanvas(savedCanvas):
            let updatedCanvas = try await dependencies.onUpdateSavedCanvasInfo(
                savedCanvas,
                presentationState.infoEditor.title.trimmingCharacters(in: .whitespacesAndNewlines),
                presentationState.infoEditor.notes
            )
            applyManagedCanvas(updatedCanvas)
        case nil:
            return
        }
    }

    func applyCurrentSavedCanvasInfo() async throws {
        try await applyCurrentCanvasInfo()
    }

    func openCanvasSaveFromInfo() async {
        do {
            try await applyCurrentCanvasInfo()
            dismissCanvasInfoEditor()
            openCanvasSaveDialog()
        } catch {
            onShowToast("Failed to update plan info")
        }
    }

    func requestCanvasInfoDismiss() {
        guard currentCanvasInfoHasChanges() else {
            dismissCanvasInfoEditor()
            return
        }
        confirmCanvasInfo()
    }

    func cancelCanvasInfoDismiss() {
        dismissCanvasInfoEditor()
    }

    func dismissCanvasInfoEditor() {
        presentationState.infoEditor.dismiss()
    }

    func confirmCanvasInfo() {
        guard canConfirmCurrentCanvasInfo() else {
            return
        }

        switch presentationState.infoEditor.target {
        case .draft:
            dependencies.onApplyDraftCanvasInfo(
                presentationState.infoEditor.title,
                presentationState.infoEditor.notes
            )
            dismissCanvasInfoEditor()
        case .savedCanvas:
            guard currentCanvasInfoHasChanges() else {
                dismissCanvasInfoEditor()
                return
            }
            Task {
                do {
                    try await applyCurrentSavedCanvasInfo()
                    dismissCanvasInfoEditor()
                } catch {
                    onShowToast("Failed to update plan info")
                }
            }
        case nil:
            break
        }
    }

    func openSelectedDrawingStats(
        selectedDrawing: MapDrawing?,
        isEditable: Bool,
        focusTitleOnOpen: Bool = false
    ) {
        guard let selectedDrawing else {
            return
        }
        trackingState.drawingStatsSheetState = openDrawingStatsSheet(
            drawing: selectedDrawing,
            isEditable: isEditable,
            focusTitleOnOpen: focusTitleOnOpen
        )
    }

    func syncDrawingStatsRestoration() {
        trackingState.drawingStatsSheetState = restoreDrawingStatsSheet(
            restoreState: makeDrawingStatsSheetRestoreState(trackingState.drawingStatsSheetState),
            drawings: drawingCanvasState.drawings,
            lineElevationState: trackingState.drawingStatsSheetState?.lineElevationState ?? .idle
        )
    }

    func dismissDrawingStats() {
        trackingState.drawingStatsSheetState = nil
    }

    func cancelDrawingStatsDismiss() {
        trackingState.drawingStatsSheetState = nil
    }

    func requestDrawingStatsDismiss() {
        guard let sheetState = trackingState.drawingStatsSheetState else {
            return
        }
        if sheetState.isEditable {
            confirmDrawingStats(title: sheetState.title, notes: sheetState.notes)
        }
        trackingState.drawingStatsSheetState = nil
    }

    func confirmDrawingStats(title: String, notes: String) {
        guard let drawing = trackingState.drawingStatsSheetState?.drawing else {
            trackingState.drawingStatsSheetState = nil
            return
        }
        drawingCanvasState.updateDrawingInfo(drawingID: drawing.id, title: title, notes: notes)
        if let updated = drawingCanvasState.drawings.first(where: { $0.id == drawing.id }) {
            trackingState.drawingStatsSheetState = DrawingStatsSheetState(
                drawing: updated,
                title: title,
                notes: notes,
                isEditable: trackingState.drawingStatsSheetState?.isEditable ?? true,
                focusTitleOnOpen: trackingState.drawingStatsSheetState?.focusTitleOnOpen ?? false,
                lineElevationState: trackingState.drawingStatsSheetState?.lineElevationState ?? .idle
            )
        } else {
            trackingState.drawingStatsSheetState = nil
        }
    }

    func openCanvasExport() {
        guard canCopyOrExportCurrentCanvas else {
            onShowToast("Copying and exporting are disabled for this shared plan.")
            return
        }
        let context = buildDrawingSessionCanvasExportContext(
            drawings: drawingCanvasState.snapshotDrawings(),
            regionID: context.selectedTargetRegionID,
            canvasName: dependencies.drawingCanvasSession.currentCanvasName,
            canvasNotes: dependencies.drawingCanvasSession.currentCanvasNotes,
            canvasID: dependencies.drawingCanvasSession.currentCanvasSourceID,
            selectedDrawingID: drawingCanvasState.selectedDrawingID,
            hasActiveStroke: drawingCanvasState.hasActiveStroke
        )
        presentCanvasExport(context: context, preferredScope: .selectedDrawing)
    }

    func openSavedCanvasExport(_ savedCanvas: SavedCanvas) {
        guard savedCanvas.canCopyOrExportCloudDocument else {
            onShowToast("Copying and exporting are disabled for this shared plan.")
            return
        }
        presentationState.isPresentingCanvasPicker = false
        let context = buildSavedCanvasExportContext(savedCanvas)
        presentCanvasExport(context: context, preferredScope: .entireCanvas)
    }

    func presentCanvasExport(
        context: CanvasExportContext,
        preferredScope: ExportScope
    ) {
        presentationState.export.present(context: context, preferredScope: preferredScope)
    }

    func dismissCanvasExportDialog() {
        presentationState.export.dismissDialog()
    }

    func syncCanvasExportScope(_ newScope: ExportScope) {
        guard let canvasExportContext = presentationState.export.context else {
            return
        }
        let availableFormats = canvasExportContext.availableFormats(for: newScope)
        if !availableFormats.contains(presentationState.export.format), let firstFormat = availableFormats.first {
            presentationState.export.format = firstFormat
        }
        presentationState.export.syncFileName()
    }

    func syncCanvasExportFormat() {
        guard presentationState.export.context != nil else {
            return
        }
        presentationState.export.syncFileName()
    }

    func confirmCanvasExport() {
        guard presentationState.export.context != nil else {
            return
        }

        do {
            let exportDocument = try presentationState.export.buildDocument(using: dependencies.recordingRepository)
            presentationState.export.dismissDialog()
            presentationState.export.document = exportDocument
        } catch GeoJSONExportError.selectedDrawingRequired {
            onShowToast("Select a drawing first")
        } catch GeoJSONExportError.selectedDrawingUnavailable {
            onShowToast("Selected drawing is no longer available")
        } catch GeoJSONExportError.invalidGeometry {
            onShowToast("Unable to export drawing geometry")
        } catch {
            onShowToast("Failed to export plan")
        }
    }

    func completeCanvasExport(_ exportDocument: ExportedCanvasDocument) {
        onShowToast("Exported \(exportDocument.fileName)")
        cleanupCanvasExportDocument(exportDocument)
    }

    func cancelCanvasExport(_ exportDocument: ExportedCanvasDocument) {
        cleanupCanvasExportDocument(exportDocument)
    }

    func cleanupCanvasExportDocument(_ exportDocument: ExportedCanvasDocument) {
        try? FileManager.default.removeItem(at: exportDocument.fileURL.deletingLastPathComponent())
        presentationState.export.document = nil
    }

    func importCanvas(_ sourceURL: URL, activeRegionID: String?) {
        presentationState.isPresentingCanvasImport = false

        do {
            let outcome = try importSharedGeoJSONCanvas(
                sourceURL: sourceURL,
                activeRegionID: activeRegionID,
                planRegionResolver: dependencies.planRegionResolver,
                onImportGeoJSONCanvas: dependencies.onImportGeoJSONCanvas
            )
            onShowToast(outcome.successMessage(activeRegionID: activeRegionID))
        } catch {
            onShowToast(sharedMapImportErrorMessage(error, kind: .geoJSON))
        }
    }

    func createNewCanvas() {
        requestNewCanvasWithCloseCheck(
            regionID: context.selectedTargetRegionID,
            drawingCanvasSession: dependencies.drawingCanvasSession,
            requestCanvasCloseIfDirty: dependencies.onRequestCloseDrawing,
            clearTrackedLine: dependencies.onClearDisplayedRoute,
            dismissPicker: {
                self.presentationState.isPresentingCanvasPicker = false
            },
            enterDrawSession: dependencies.onBeginDrawing
        )
    }

    func beginPlanning() {
        if canvasSaveMode.requiresCopy && !canCopyOrExportCurrentCanvas {
            createNewCanvas()
            return
        }

        dependencies.onBeginDrawing()
    }

    func reopenCurrentDraftCanvas() {
        presentationState.isPresentingCanvasPicker = false
        beginPlanning()
    }

    func openSavedCanvas(_ savedCanvas: SavedCanvas) {
        if savedCanvas.cloud.syncStatus == .outOfDate {
            Task {
                guard let updated = await applyAvailableUpdate(savedCanvas) else {
                    return
                }
                openResolvedSavedCanvas(updated)
            }
            return
        }

        openResolvedSavedCanvas(savedCanvas)
    }

    private func openResolvedSavedCanvas(_ savedCanvas: SavedCanvas) {
        requestSavedCanvasOpenWithCloseCheck(
            regionID: context.selectedTargetRegionID,
            currentCanvasSourceID: dependencies.drawingCanvasSession.currentCanvasSourceID,
            savedCanvas: savedCanvas,
            requestCanvasCloseIfDirty: dependencies.onRequestCloseDrawing,
            clearTrackedLine: dependencies.onClearDisplayedRoute,
            loadCanvas: {
                self.dependencies.onLoadSavedCanvas($0)
            },
            dismissPicker: { Task { @MainActor in self.presentationState.isPresentingCanvasPicker = false } },
            completeCanvasOpen: {
                Task { @MainActor in
                    self.onRequestGeometryCameraForDrawings(savedCanvas.drawings)
                    if !savedCanvas.canCopyOrExportCloudDocument {
                        self.dependencies.onPresentCanvasView()
                    } else {
                        self.dependencies.onBeginDrawing()
                    }
                    if shouldAutoOpenExternalPlanInfo(
                        notes: savedCanvas.notes,
                        ownerUserID: savedCanvas.cloud.ownerUserID,
                        currentUserID: savedCanvas.userID
                    ) {
                        self.openSavedCanvasInfo(
                            savedCanvas,
                            prefersCompactPresentation: true
                        )
                    }
                }
            }
        )
    }

    func openSavedCanvasInfo(
        _ savedCanvas: SavedCanvas,
        prefersCompactPresentation: Bool = false
    ) {
        presentationState.infoEditor.openSavedCanvas(
            savedCanvas,
            isEditable: savedCanvas.canEditCloudDocument,
            prefersCompactPresentation: prefersCompactPresentation
        )
    }

    func deleteSavedCanvas(_ savedCanvas: SavedCanvas, deleteCloudCopy: Bool) async {
        do {
            try await dependencies.onDeleteSavedCanvas(savedCanvas, deleteCloudCopy)
            onShowToast("Deleted \(savedCanvas.name)")
        } catch {
            onShowToast("Failed to delete plan")
        }
    }

    func closeDrawingTools() {
        closeDrawingPalette(setActivityState: dependencies.onActivityStateChange)
    }

    func startSelectedDrawingLineTracking(selectedDrawing: MapDrawing?) {
        guard let selectedDrawing, selectedDrawing.isTrackableLineDrawing else {
            return
        }
        trackingState.startTracking(.drawing(selectedDrawing.id))
    }

    func startDisplayedSavedRouteTracking() {
        guard let displayedSavedRecording = context.displayedSavedRecording else {
            return
        }
        startSavedRouteLineTracking(displayedSavedRecording)
    }

    func startSavedRouteLineTracking(_ displayedSavedRecording: DisplayedSavedRecording) {
        guard let target = savedRouteToTrackedLineTarget(
            recordingID: displayedSavedRecording.recording.id,
            routeRegionID: displayedSavedRecording.recording.regionMetadata.regionID,
            points: displayedSavedRecording.points
        ) else {
            return
        }
        trackingState.startTracking(target)
    }

    func stopLineTracking() {
        trackingState.clearTracking()
    }

    func syncLineTrackingEffect(currentLocation: MapCurrentLocation?) {
        let resolution = resolveLineTrackingEffectResolution(
            trackedLineTarget: trackingState.trackedLineTarget,
            trackedLineDrawing: resolvedTrackedLineDrawing(),
            currentLocation: currentLocation
        )
        trackingState.applyLineTrackingResolution(resolution)
    }

    func syncCanvasEffectsForTargetChange() {
        performMapScreenCanvasEffect(
            trigger: .targetChange,
            stopLineTracking: stopLineTracking,
            syncCanvasInfoEditorRestoration: syncCanvasInfoEditorRestoration,
            syncDrawingStatsRestoration: syncDrawingStatsRestoration
        )
    }

    func syncCanvasEffectsForRegionNavigationChange() {
        performMapScreenCanvasEffect(
            trigger: .regionNavigationChange,
            stopLineTracking: stopLineTracking,
            syncCanvasInfoEditorRestoration: syncCanvasInfoEditorRestoration,
            syncDrawingStatsRestoration: syncDrawingStatsRestoration
        )
    }

    func syncCanvasEffectsForActivityChange() {
        performMapScreenCanvasEffect(
            trigger: .activityChange,
            stopLineTracking: stopLineTracking,
            syncCanvasInfoEditorRestoration: syncCanvasInfoEditorRestoration,
            syncDrawingStatsRestoration: syncDrawingStatsRestoration
        )
    }

    func syncCanvasExportPresentationForScopeChange() {
        syncCanvasExportScope(presentationState.export.scope)
    }

    func syncCanvasExportPresentationForFormatChange() {
        syncCanvasExportFormat()
    }

    func refreshSelectedPoiElevation(
        queryElevationMeters: (GeoPoint) -> Double?
    ) {
        guard let elevationUpdate = resolveSelectedPoiElevationUpdate(
            selectedDrawing: selectedDrawing(),
            queryElevationMeters: queryElevationMeters
        ) else {
            return
        }

        drawingCanvasState.updatePOIElevation(
            drawingID: elevationUpdate.drawingID,
            elevationMeters: elevationUpdate.elevationMeters
        )
    }

    func refreshDrawingStatsLineElevation(
        forceReload: Bool,
        isMapReady: Bool,
        rasterDEMSourceID: String?,
        queryElevationMeters: (GeoPoint) -> Double?
    ) {
        guard let sheetState = trackingState.drawingStatsSheetState,
              sheetState.drawing.featureType == .line else {
            return
        }

        if !forceReload {
            switch sheetState.lineElevationState {
            case .idle:
                break
            case .loading, .loaded, .failed:
                return
            }
        }

        let drawing = sheetState.drawing
        let title = sheetState.title
        let notes = sheetState.notes
        let isEditable = sheetState.isEditable
        let focusTitleOnOpen = sheetState.focusTitleOnOpen
        let samplingConfig = DrawingLineElevationSamplingConfig(
            minimumSpacingMeters: 10,
            targetSampleCount: 1_200,
            maxProfileSamples: defaultMaximumElevationProfileSamples
        )

        trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: title,
            notes: notes,
            isEditable: isEditable,
            focusTitleOnOpen: focusTitleOnOpen,
            lineElevationState: .loading
        )

        guard isMapReady else {
            return
        }

        let hasRasterDEMSource = rasterDEMSourceID?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .isEmpty == false
        guard hasRasterDEMSource else {
            trackingState.drawingStatsSheetState = DrawingStatsSheetState(
                drawing: drawing,
                title: title,
                notes: notes,
                isEditable: isEditable,
                focusTitleOnOpen: focusTitleOnOpen,
                lineElevationState: .failed(.missingRasterDemSource)
            )
            return
        }

        let result = buildDrawingLineElevationProfile(
            drawing: drawing,
            queryElevationMeters: queryElevationMeters,
            samplingConfig: samplingConfig
        )

        guard trackingState.drawingStatsSheetState?.drawing.id == drawing.id else {
            return
        }

        let nextLineElevationState: DrawingStatsLineElevationState
        if let failureReason = result.failureReason {
            nextLineElevationState = .failed(failureReason)
        } else if let profile = result.profile {
            nextLineElevationState = .loaded(
                profile: profile,
                stats: result.stats,
                partialFailureCount: result.partialFailureCount
            )
        } else {
            nextLineElevationState = .failed(.noData)
        }

        trackingState.drawingStatsSheetState = DrawingStatsSheetState(
            drawing: drawing,
            title: title,
            notes: notes,
            isEditable: isEditable,
            focusTitleOnOpen: focusTitleOnOpen,
            lineElevationState: nextLineElevationState
        )
    }

    func refreshSelectedPoiDistanceDisplay(
        currentLocation: MapCurrentLocation?,
        loadFallbackLastKnownLocation: @escaping @Sendable () async -> PoiDistanceLocationFix?
    ) async {
        guard let activeSelectedDrawing = selectedDrawing() else {
            trackingState.selectedPoiDistanceDisplay = nil
            return
        }
        guard let poiPoint = activeSelectedDrawing.selectedPoiPointOrNull() else {
            trackingState.selectedPoiDistanceDisplay = nil
            return
        }

        let selectedDrawingID = activeSelectedDrawing.id
        let currentFix = currentLocation.map(PoiDistanceLocationFix.init)
        let nowUptimeSeconds = ProcessInfo.processInfo.systemUptime
        let display = await resolveSelectedPoiDistanceDisplay(
            poiPoint: poiPoint,
            currentUserLocation: currentFix,
            nowUptimeSeconds: nowUptimeSeconds,
            loadFallbackLastKnownLocation: loadFallbackLastKnownLocation
        )

        guard selectedDrawing()?.id == selectedDrawingID,
              selectedDrawing()?.selectedPoiPointOrNull() == poiPoint else {
            return
        }
        trackingState.selectedPoiDistanceDisplay = display
    }
}

struct LineTrackingEffectKey: Equatable {
    let trackedLineTarget: TrackedLineTarget?
    let trackedLineDrawing: MapDrawing?
    let currentLocation: MapCurrentLocation?
}

