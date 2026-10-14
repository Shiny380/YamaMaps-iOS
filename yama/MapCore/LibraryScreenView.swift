import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum LibraryTab: String, CaseIterable, Equatable {
    case plans
    case activities

    var title: String {
        switch self {
        case .activities:
            "Activities"
        case .plans:
            "Plans"
        }
    }

    var emptyMessage: String {
        switch self {
        case .activities:
            "No saved activities across your regions yet."
        case .plans:
            "No saved canvases across your regions yet."
        }
    }

    var systemImage: String {
        switch self {
        case .activities:
            "figure.walk"
        case .plans:
            "pencil.and.ruler"
        }
    }
}

struct LibraryLoadedContent: Equatable, Sendable {
    let canvasGroups: [LibraryRegionGroup<LibraryCanvasRow>]
    let cloudOnlyPlanRows: [CloudOnlyPlanRow]
    let recordingGroups: [LibraryRegionGroup<LibraryRecordingRow>]

    init(
        canvasGroups: [LibraryRegionGroup<LibraryCanvasRow>],
        cloudOnlyPlanRows: [CloudOnlyPlanRow] = [],
        recordingGroups: [LibraryRegionGroup<LibraryRecordingRow>]
    ) {
        self.canvasGroups = canvasGroups
        self.cloudOnlyPlanRows = cloudOnlyPlanRows
        self.recordingGroups = recordingGroups
    }

    static let empty = LibraryLoadedContent(canvasGroups: [], recordingGroups: [])
}

func resolveLibraryTab(savedKey: String?) -> String {
    LibraryTab(rawValue: savedKey ?? "")?.rawValue ?? LibraryTab.plans.rawValue
}

func libraryItemDisplayTitle(_ value: String?) -> String {
    guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
        return "No title"
    }
    return trimmed
}

private let librarySelectedTabStorageKey = "library.selected-tab"

private struct LibraryCanvasInfoEditorState {
    var isPresenting = false
    var savedCanvas: SavedCanvas?
    var title = ""
    var notes = ""

    var target: CanvasInfoEditorTarget? {
        savedCanvas.map(CanvasInfoEditorTarget.savedCanvas)
    }

    mutating func open(_ savedCanvas: SavedCanvas) {
        self.savedCanvas = savedCanvas
        title = savedCanvas.name
        notes = savedCanvas.notes
        isPresenting = true
    }

    mutating func apply(_ savedCanvas: SavedCanvas, overwriteDraftValues: Bool = false) {
        let previousCanvas = self.savedCanvas
        self.savedCanvas = savedCanvas

        guard !overwriteDraftValues, let previousCanvas else {
            title = savedCanvas.name
            notes = savedCanvas.notes
            return
        }

        let rebasedDraft = rebaseSavedCanvasInfoDraft(
            previousCanvas: previousCanvas,
            updatedCanvas: savedCanvas,
            title: title,
            notes: notes
        )
        title = rebasedDraft.title
        notes = rebasedDraft.notes
    }

    mutating func dismiss() {
        isPresenting = false
        savedCanvas = nil
        title = ""
        notes = ""
    }
}

enum SavedCanvasPublishAction {
    case load
    case publish
    case applyMetadata
    case rebuild
    case unpublish
}

private struct LibraryCanvasConflictDialogState {
    let canvas: SavedCanvas
    let prompt: GeoJSONSyncConflictPrompt
}

struct LibraryPublishVisibilityOption: Identifiable, Hashable {
    let visibility: GeoJSONPublishedVisibility

    var id: String { visibility.rawValue }

    var title: String {
        switch visibility {
        case .public:
            "Public"
        case .unlisted:
            "Unlisted"
        }
    }

    var description: String {
        switch visibility {
        case .public:
            "Visible in community lists and map discovery."
        case .unlisted:
            "Hidden from public lists. Only people with link can open it."
        }
    }
}

func libraryPublishVisibilityOptions() -> [LibraryPublishVisibilityOption] {
    [.public, .unlisted].map(LibraryPublishVisibilityOption.init)
}

func libraryPublishVisibilityTitle(_ visibility: GeoJSONPublishedVisibility) -> String {
    LibraryPublishVisibilityOption(visibility: visibility).title
}

func libraryPublishVisibilityDescription(_ visibility: GeoJSONPublishedVisibility) -> String {
    LibraryPublishVisibilityOption(visibility: visibility).description
}

@MainActor
struct LibraryScreenView: View {
    let controller: MapShellController

    @SceneStorage(librarySelectedTabStorageKey)
    private var selectedTabRawValue = resolveLibraryTab(savedKey: nil)
    @State private var toastMessage: String?
    @State private var planOwnershipFilter: PlanOwnershipFilter = .all
    @State private var syncFeedbackID = 0
    @State private var isSyncFeedbackSuccess = false
    @State private var canvasInfoEditor = LibraryCanvasInfoEditorState()
    @State private var pendingDeleteCanvasDialog: SavedCanvasDeleteConfirmationState?
    @State private var pendingDeleteRecordingDialog: RecordingDeleteConfirmationState?
    @State private var activeConflictDialog: LibraryCanvasConflictDialogState?
    @State private var recordingInfoEditor: RecordingInfoEditorSession?
    @State private var recordingInfoSyncState: ActivitySyncState?
    @State private var recordingInfoTitle = ""
    @State private var recordingInfoNotes = ""
    @State private var recordingInfoStatsState: RecordingInfoStatsState = .unloaded
    @State private var isPresentingRecordingInfoDismissChanges = false
    @State private var isPresentingImportPicker = false
    @State private var canvasExportContext: CanvasExportContext?
    @State private var canvasExportFileName = ""
    @State private var canvasExportDocument: ExportedCanvasDocument?
    @State private var recordingExportDocument: ExportedRecordingDocument?

    private let recordingRepository = RecordingGPXRepository()

    private var canvasManagementActions: SavedCanvasManagementActions {
        makeSavedCanvasManagementActions(
            userID: controller.user.id,
            syncCoordinator: controller.geoJSONSyncCoordinator,
            publishController: controller.canvasPublishController
        )
    }

    private var selectedTab: Binding<LibraryTab> {
        Binding(
            get: { LibraryTab(rawValue: selectedTabRawValue) ?? .activities },
            set: { selectedTabRawValue = $0.rawValue }
        )
    }

    private var emptyMessage: String {
        controller.libraryStore.loadFailureMessage ?? selectedTab.wrappedValue.emptyMessage
    }

    private var isShowingLibraryCanvasCloseDialog: Binding<Bool> {
        Binding(
            get: { controller.showsLibraryCanvasCloseDialog },
            set: { isPresented in
                if !isPresented {
                    controller.dismissPendingLibraryCanvasNavigation()
                }
            }
        )
    }

    private var isShowingLibraryCanvasSaveDialog: Binding<Bool> {
        Binding(
            get: { controller.showsLibraryCanvasSaveDialog },
            set: { isPresented in
                if !isPresented {
                    controller.dismissPendingLibraryCanvasNavigation()
                }
            }
        )
    }

    private var libraryCanvasSaveName: Binding<String> {
        Binding(
            get: { controller.libraryCanvasSaveName },
            set: { controller.updateLibraryCanvasSaveName($0) }
        )
    }

    private var libraryCloudOnlyPlanSaveChoice: Binding<CloudOnlyPlanSaveChoice> {
        Binding(
            get: { controller.libraryCloudOnlyPlanSaveChoice },
            set: { controller.updateLibraryCloudOnlyPlanSaveChoice($0) }
        )
    }

    private var librarySyncCopyToCloud: Binding<Bool> {
        Binding(
            get: { controller.librarySyncCopyToCloud },
            set: { controller.updateLibrarySyncCopyToCloud($0) }
        )
    }

    var body: some View {
        libraryPresentationBody
            .sensoryFeedback(isSyncFeedbackSuccess ? .success : .error, trigger: syncFeedbackID)
    }

    private var libraryContent: some View {
        LibraryScreenContentView(
            selectedTab: selectedTab,
            planOwnershipFilter: $planOwnershipFilter,
            currentUserID: controller.user.id,
            isLoading: controller.libraryStore.isLoadingInitial,
            emptyMessage: emptyMessage,
            content: controller.libraryStore.content,
            cloudOnlyActivities: controller.cloudOnlyActivities(),
            toastMessage: toastMessage,
            onRefreshRequested: {
                await controller.refreshLibraryFromServer()
                refreshOpenCanvasInfoEditor()
            },
            onCanvasOpenRequested: openCanvas,
            onCanvasExportRequested: openCanvasExportDialog,
            onCanvasCopyRequested: { row, name, enableSync in
                Task {
                    await createCanvasCopy(
                        row.canvas,
                        name: name,
                        enableSync: enableSync
                    )
                }
            },
            onCanvasInfoRequested: openCanvasInfoEditor,
            onCanvasDeleteRequested: deleteCanvas,
            onCloudPlanOpenRequested: openCloudPlan,
            onCloudPlanRestoreRequested: restoreCloudPlan,
            onRecordingOpenRequested: openRecording,
            onRecordingTrackRequested: trackRecording,
            onRecordingExportRequested: exportRecording,
            onRecordingInfoRequested: openRecordingInfoEditor,
            onRecordingDeleteRequested: deleteRecording,
            onCloudActivityOpenRequested: openCloudActivity,
            onRemoteActivityRestoreRequested: restoreRemoteActivity
        )
    }

    private var libraryPresentationBody: some View {
        libraryContent
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Import") {
                    isPresentingImportPicker = true
                }
                .disabled(controller.libraryStore.isLoadingInitial)
            }
        }
        .libraryScreenPresentations(
            isPresentingImportPicker: $isPresentingImportPicker,
            canvasExportContext: $canvasExportContext,
            canvasExportFileName: $canvasExportFileName,
            canvasExportDocument: $canvasExportDocument,
            recordingExportDocument: $recordingExportDocument,
            onImportDocument: { sourceURL in
                Task {
                    await importDocument(from: sourceURL)
                }
            },
            onCanvasExportConfirm: confirmCanvasExport,
            onCanvasExportComplete: handleCanvasExportComplete,
            onCanvasExportCancel: cleanupCanvasExportDocument,
            onRecordingExportComplete: handleRecordingExportComplete,
            onRecordingExportCancel: cleanupRecordingExportDocument
        )
        .task(id: controller.libraryContentContextID) {
            await controller.loadLibraryContentIfNeeded()
        }
        .onChange(of: controller.libraryStore.content) {
            refreshOpenCanvasInfoEditor()
        }
        .task(id: controller.libraryNotice) {
            guard let notice = controller.libraryNotice else {
                return
            }
            showToast(notice)
            controller.consumeLibraryNotice()
        }
        .sheet(isPresented: Binding(
            get: { canvasInfoEditor.isPresenting },
            set: { if !$0 { requestCanvasInfoDismiss() } }
        )) {
            if let savedCanvas = canvasInfoEditor.savedCanvas {
                libraryCanvasInfoSheet(savedCanvas)
            }
        }
        .sheet(item: $recordingInfoEditor) { editor in
            libraryRecordingInfoSheet(editor)
        }
        .sheet(isPresented: isShowingLibraryCanvasSaveDialog) {
            CanvasSaveDialogView(
                canvasName: libraryCanvasSaveName,
                showsCloudOnlyOptions: controller.isSavingCloudOnlyPlanFromLibrary,
                cloudOnlyPlanSaveChoice: libraryCloudOnlyPlanSaveChoice,
                syncCopyToCloud: librarySyncCopyToCloud,
                onDismiss: controller.dismissPendingLibraryCanvasNavigation,
                onConfirm: {
                    Task { await controller.savePendingLibraryCanvasNavigation() }
                }
            )
            .presentationDetents([.height(controller.isSavingCloudOnlyPlanFromLibrary ? 340 : 220), .large])
            .presentationDragIndicator(.visible)
        }
        .alert("Save canvas changes?", isPresented: isShowingLibraryCanvasCloseDialog) {
            Button("Cancel", role: .cancel) {
                controller.dismissPendingLibraryCanvasNavigation()
            }
            Button("Discard", role: .destructive) {
                controller.continuePendingLibraryCanvasNavigation(discardCurrentDraft: true)
            }
            Button("Save") {
                Task { await controller.confirmPendingLibraryCanvasCloseSave() }
            }
        } message: {
            Text("Current draft has unsaved changes. Save before closing it?")
        }
        .sheet(item: $pendingDeleteCanvasDialog) { state in
            LibraryDeleteConfirmationSheet(
                itemLabel: "plan",
                hasCloudCopy: state.hasCloudCopy,
                onDismiss: { pendingDeleteCanvasDialog = nil },
                onConfirm: { deleteCloudCopy in
                    await confirmDeleteCanvas(state.canvas, deleteCloudCopy: deleteCloudCopy)
                }
            )
            .presentationDetents([.height(state.hasCloudCopy ? 240 : 190)])
        }
        .sheet(item: $pendingDeleteRecordingDialog) { state in
            LibraryDeleteConfirmationSheet(
                itemLabel: "activity",
                hasCloudCopy: state.hasCloudCopy,
                onDismiss: { pendingDeleteRecordingDialog = nil },
                onConfirm: { deleteCloudCopy in
                    await confirmDeleteRecording(state.row, deleteCloudCopy: deleteCloudCopy)
                }
            )
            .presentationDetents([.height(state.hasCloudCopy ? 240 : 190)])
        }
        .confirmationDialog(
            activeConflictDialog?.prompt.title ?? "",
            isPresented: Binding(
                get: { activeConflictDialog != nil },
                set: { if !$0 { activeConflictDialog = nil } }
            ),
            titleVisibility: .visible,
            presenting: activeConflictDialog
        ) { state in
            ForEach(state.prompt.actions, id: \.label) { action in
                Button(action.label) {
                    Task { await resolveCanvasConflict(state.canvas, action: action.action) }
                }
            }
            Button("Cancel", role: .cancel) {
                activeConflictDialog = nil
            }
        } message: { state in
            Text(state.prompt.message)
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
        .task(id: toastMessage) {
            guard let toastMessage else {
                return
            }
            try? await Task.sleep(for: .seconds(3))
            guard self.toastMessage == toastMessage else {
                return
            }
            self.toastMessage = nil
        }
    }

    private func reloadLibrary() async {
        await controller.refreshLibraryContent()
        refreshOpenCanvasInfoEditor()
    }

    private func refreshOpenCanvasInfoEditor() {
        guard let canvasID = canvasInfoEditor.savedCanvas?.id else {
            return
        }
        guard let refreshedCanvas = controller.libraryStore.content.canvasGroups
            .flatMap(\.items)
            .first(where: { $0.canvas.id == canvasID })?.canvas else {
            return
        }
        canvasInfoEditor.apply(refreshedCanvas)
    }

    private func openCanvas(_ row: LibraryCanvasRow) {
        controller.requestLibraryCanvasOpen(row.canvas)
    }

    private func openRecording(_ row: LibraryRecordingRow) {
        requestRecordingOpen(row, startTrackingAfterDisplay: false)
    }

    private func trackRecording(_ row: LibraryRecordingRow) {
        requestRecordingOpen(row, startTrackingAfterDisplay: true)
    }

    private func requestRecordingOpen(_ row: LibraryRecordingRow, startTrackingAfterDisplay: Bool) {
        controller.requestLibraryRecordingOpen(
            row.recording,
            startTrackingAfterDisplay: startTrackingAfterDisplay
        )
    }

    private func importDocument(from sourceURL: URL) async {
        let displayName = CanvasDocumentIO.resolveDisplayName(sourceURL: sourceURL)
        let mimeType = try? sourceURL.resourceValues(forKeys: [.contentTypeKey]).contentType?.preferredMIMEType
        guard let route = resolveLibraryImportRoute(
            mimeType: mimeType,
            displayName: displayName,
            lastPathComponent: sourceURL.lastPathComponent
        ) else {
            showToast(LibraryImportSupport.unsupportedMessage)
            return
        }

        do {
            switch route.kind {
            case .geoJSON:
                let outcome = try importSharedGeoJSONCanvas(
                    sourceURL: sourceURL,
                    activeRegionID: nil,
                    planRegionResolver: controller.makePlanRegionResolver(),
                    onImportGeoJSONCanvas: controller.importGeoJSONCanvas
                )
                selectedTabRawValue = route.tab.rawValue
                await reloadLibrary()
                showToast(outcome.successMessage(activeRegionID: nil))
            case .gpx:
                let outcome = try importGPXRecording(
                    sourceURL: sourceURL,
                    currentUserID: controller.user.id,
                    activeRegionID: nil,
                    rootAvailableRegion: controller.rootNavRegion,
                    repository: recordingRepository
                )
                selectedTabRawValue = route.tab.rawValue
                await controller.queueAutomaticActivitySync()
                await reloadLibrary()
                showToast(outcome.successMessage(activeRegionID: nil))
            }
        } catch {
            showToast(sharedMapImportErrorMessage(error, kind: route.kind))
        }
    }

    private func openCanvasExportDialog(_ row: LibraryCanvasRow) {
        guard row.canvas.canCopyOrExportCloudDocument else {
            showToast("Copying and exporting are disabled for this shared plan.")
            return
        }
        let exportContext = buildSavedCanvasExportContext(row.canvas)
        canvasExportContext = exportContext
        canvasExportFileName = buildDrawingExportFileName(
            regionID: exportContext.metadata.regionID,
            canvasName: exportContext.metadata.canvasName,
            selectedDrawingID: nil,
            scope: .entireCanvas,
            format: .geoJSON
        )
    }

    private func openCanvasInfoEditor(_ row: LibraryCanvasRow) {
        canvasInfoEditor.open(row.canvas)
    }

    private func requestCanvasInfoDismiss() {
        guard hasCanvasInfoChanges(
            target: canvasInfoEditor.target,
            currentCanvasName: nil,
            currentCanvasNotes: "",
            title: canvasInfoEditor.title,
            notes: canvasInfoEditor.notes
        ) else {
            dismissCanvasInfoEditor()
            return
        }
        confirmCanvasInfo()
    }

    private func cancelCanvasInfoDismiss() {
        dismissCanvasInfoEditor()
    }

    private func dismissCanvasInfoEditor() {
        canvasInfoEditor.dismiss()
    }

    private func confirmCanvasInfo() {
        guard canConfirmCanvasInfo(target: canvasInfoEditor.target, title: canvasInfoEditor.title) else {
            return
        }
        guard hasCanvasInfoChanges(
            target: canvasInfoEditor.target,
            currentCanvasName: nil,
            currentCanvasNotes: "",
            title: canvasInfoEditor.title,
            notes: canvasInfoEditor.notes
        ) else {
            dismissCanvasInfoEditor()
            return
        }

        Task {
            do {
                try await applyCanvasInfoChanges()
                dismissCanvasInfoEditor()
            } catch {
                showToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't update plan info right now."))
            }
        }
    }

    private func applyCanvasInfoChanges() async throws {
        guard canConfirmCanvasInfo(target: canvasInfoEditor.target, title: canvasInfoEditor.title),
              let savedCanvas = canvasInfoEditor.savedCanvas else {
            return
        }
        guard let coordinator = controller.geoJSONSyncCoordinator else {
            throw SavedCanvasManagementUnavailableError()
        }
        guard hasCanvasInfoChanges(
            target: canvasInfoEditor.target,
            currentCanvasName: nil,
            currentCanvasNotes: "",
            title: canvasInfoEditor.title,
            notes: canvasInfoEditor.notes
        ) else {
            return
        }

        let updatedCanvas = try await coordinator.saveCanvasAndScheduleSync(
            userID: controller.user.id,
            regionID: savedCanvas.regionID,
            canvasID: savedCanvas.id,
            name: canvasInfoEditor.title.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: canvasInfoEditor.notes,
            drawings: savedCanvas.drawings
        )
        canvasInfoEditor.apply(updatedCanvas)
        await reloadLibrary()
    }

    private func deleteCanvas(_ row: LibraryCanvasRow) {
        pendingDeleteCanvasDialog = SavedCanvasDeleteConfirmationState(canvas: row.canvas)
    }

    private func requestConflictResolution(_ savedCanvas: SavedCanvas) {
        if savedCanvas.cloud.syncStatus == .outOfDate {
            Task {
                await resolveCanvasConflict(savedCanvas, action: .syncLocal)
            }
            return
        }
        guard let prompt = buildLibraryCanvasSyncUIState(canvas: savedCanvas).conflictPrompt else {
            return
        }
        activeConflictDialog = LibraryCanvasConflictDialogState(canvas: savedCanvas, prompt: prompt)
    }

    private func enableCanvasSync(_ savedCanvas: SavedCanvas) async {
        do {
            let updatedCanvas = try await canvasManagementActions.enableSync(savedCanvas)
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryEnableSyncSuccessMessage(canvas: savedCanvas), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't enable sync right now."), isSuccess: false)
        }
    }

    private func disableCanvasSync(_ savedCanvas: SavedCanvas) async {
        do {
            let updatedCanvas = try await canvasManagementActions.disableSync(savedCanvas)
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryDisableSyncSuccessMessage(canvas: savedCanvas), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't disable sync right now."), isSuccess: false)
        }
    }

    private func retryCanvasSync(_ savedCanvas: SavedCanvas) async {
        do {
            let updatedCanvas = try await canvasManagementActions.retrySync(savedCanvas)
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryRetrySyncSuccessMessage(), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't sync this plan right now."), isSuccess: false)
        }
    }

    private func resolveCanvasConflict(_ savedCanvas: SavedCanvas, action: GeoJSONSyncConflictAction) async {
        activeConflictDialog = nil
        do {
            let updatedCanvas = try await canvasManagementActions.resolveSyncConflict(savedCanvas, action)
            canvasInfoEditor.apply(updatedCanvas)
            if action == .syncLocal, updatedCanvas.cloud.syncStatus == .conflict {
                showSyncToast(
                    "This plan changed locally and in the cloud. Review the conflict before syncing.",
                    isSuccess: false
                )
            } else {
                showSyncToast(buildLibraryConflictResolutionSuccessMessage(action: action), isSuccess: true)
            }
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't resolve sync right now."), isSuccess: false)
        }
    }

    private func confirmDeleteCanvas(_ savedCanvas: SavedCanvas, deleteCloudCopy: Bool) async {
        do {
            try await controller.deleteSavedCanvas(savedCanvas, deleteCloudCopy: deleteCloudCopy)
            if canvasInfoEditor.savedCanvas?.id == savedCanvas.id {
                dismissCanvasInfoEditor()
            }
            await reloadLibrary()
            showToast(buildLibraryDeleteCanvasSuccessMessage(deleteCloudCopy: deleteCloudCopy))
        } catch {
            showToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't delete this plan right now."))
        }
    }

    private func refreshPublishState(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let updatedCanvas = try await canvasManagementActions.refreshPublishState(savedCanvas)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func publishDocument(
        _ savedCanvas: SavedCanvas,
        request: GeoJSONPublishUpsertRequest
    ) async throws -> SavedCanvas {
        let updatedCanvas = try await canvasManagementActions.publish(savedCanvas, request)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func patchPublishMetadata(
        _ savedCanvas: SavedCanvas,
        request: GeoJSONPublishMetadataPatchRequest
    ) async throws -> SavedCanvas {
        let updatedCanvas = try await canvasManagementActions.patchPublishMetadata(savedCanvas, request)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func rebuildPublishedSnapshot(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let updatedCanvas = try await canvasManagementActions.rebuildPublishedSnapshot(savedCanvas)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func unpublishDocument(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let updatedCanvas = try await canvasManagementActions.unpublish(savedCanvas)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func confirmCanvasExport() {
        guard let canvasExportContext else {
            return
        }

        do {
            canvasExportDocument = try buildCanvasExportDocument(
                context: canvasExportContext,
                scope: .entireCanvas,
                format: .geoJSON,
                fileName: canvasExportFileName,
                recordingRepository: recordingRepository
            )
            self.canvasExportContext = nil
        } catch {
            showToast("GeoJSON export failed.")
        }
    }

    private func createCanvasCopy(
        _ canvas: SavedCanvas,
        name: String,
        enableSync: Bool
    ) async {
        do {
            _ = try await controller.createCanvasCopy(
                canvas,
                name: name,
                enableSync: enableSync
            )
            showToast("Plan copy created.")
        } catch {
            showToast(
                resolveLibraryActionErrorMessage(
                    error,
                    fallback: "Couldn't create a copy."
                )
            )
        }
    }

    private func libraryRecordingInfoSheet(_ editor: RecordingInfoEditorSession) -> some View {
        RecordingInfoEditorView(
            confirmLabel: recordingInfoConfirmLabel(editor: editor, title: recordingInfoTitle, notes: recordingInfoNotes),
            requiresNonBlankTitle: true,
            title: $recordingInfoTitle,
            notes: $recordingInfoNotes,
            statsState: recordingInfoStatsState,
            hasChanges: hasRecordingInfoChanges(editor: recordingInfoEditor, title: recordingInfoTitle, notes: recordingInfoNotes),
            syncChip: buildLibraryActivitySyncUIState(state: recordingInfoSyncState).chip,
            syncAction: recordingInfoSyncAction(for: editor.savedRecording),
            onLoadStats: loadRecordingInfoStats,
            onDismiss: requestRecordingInfoDismiss,
            onConfirm: confirmRecordingInfo
        )
    }

    private func libraryCanvasInfoSheet(_ savedCanvas: SavedCanvas) -> some View {
        let currentCanvas = canvasInfoEditor.savedCanvas ?? savedCanvas
        let sharingContext: GeoJSONDocumentSharingContext? = {
            guard let documentID = currentCanvas.cloud.cloudDocumentID,
                  !currentCanvas.isLinkOnlyCloudAccess else {
                return nil
            }
            return GeoJSONDocumentSharingContext(
                documentID: documentID,
                ownerUserID: currentCanvas.cloud.ownerUserID ?? currentCanvas.userID,
                permission: currentCanvas.effectiveCloudPermission,
                currentUserID: controller.user.id,
                restrictions: currentCanvas.cloud.restrictions
            )
        }()
        let onLeftSharedPlan: () async -> Void = {
            try? await controller.deleteSavedCanvas(currentCanvas, deleteCloudCopy: false)
            dismissCanvasInfoEditor()
            await controller.refreshPlanSharingState()
            await reloadLibrary()
        }
        return CanvasInfoSheetView(
            canvas: { canvasInfoEditor.savedCanvas ?? savedCanvas },
            title: $canvasInfoEditor.title,
            notes: $canvasInfoEditor.notes,
            requiresNonBlankTitle: canvasInfoEditor.target?.requiresNonBlankTitle == true,
            stats: buildCanvasInfoStats(drawings: savedCanvas.drawings),
            isEditable: currentCanvas.canEditCloudDocument,
            sharingContext: sharingContext,
            sharingDataSource: controller.geoJSONSharingDataSource,
            currentUserHasActivePro: controller.entitlements.hasActivePro,
            onSharingProFeatureRequired: { feature in
                Task { @MainActor in
                    do {
                        try await applyCanvasInfoChanges()
                    } catch {
                        showToast(resolveLibraryActionErrorMessage(
                            error,
                            fallback: "Couldn't update plan info right now."
                        ))
                        return
                    }
                    dismissCanvasInfoEditor()
                    await Task.yield()
                    controller.presentProFeaturePrompt(for: feature)
                }
            },
            onLeftSharedPlan: onLeftSharedPlan,
            onCreateCopy: { name, enableSync in
                Task {
                    await createCanvasCopy(
                        currentCanvas,
                        name: name,
                        enableSync: enableSync
                    )
                }
            },
            onCancel: cancelCanvasInfoDismiss,
            onDismiss: requestCanvasInfoDismiss,
            onApplyChanges: { try await applyCanvasInfoChanges() },
            onEnableSyncRequested: { canvas in
                await enableCanvasSync(canvas)
                return canvasInfoEditor.savedCanvas
            },
            onDisableSyncRequested: { canvas in
                await disableCanvasSync(canvas)
                return canvasInfoEditor.savedCanvas
            },
            onRetrySyncRequested: { canvas in
                await retryCanvasSync(canvas)
                return canvasInfoEditor.savedCanvas
            },
            onResolveSyncRequested: requestConflictResolution,
            onRefreshPublishState: refreshPublishState,
            onPublishRequested: { canvas, request in try await publishDocument(canvas, request: request) },
            onPatchPublishMetadata: { canvas, request in try await patchPublishMetadata(canvas, request: request) },
            onRebuildPublishedSnapshot: rebuildPublishedSnapshot,
            onUnpublishRequested: unpublishDocument,
            availability: CanvasInfoSheetAvailability(
                publishUnavailableMessage: currentCanvas.isLinkOnlyCloudAccess
                    ? "Publishing isn't available for plans shared via link."
                    : nil
            ),
            cachedAvatarData: controller.cachedProfileAvatarData(path:),
            refreshAvatarData: controller.refreshProfileAvatarData(path:)
        )
    }

    private func openRecordingInfoEditor(_ row: LibraryRecordingRow) {
        recordingInfoSyncState = row.activitySyncState
        let state = openSavedRecordingInfoEditor(
            savedRecording: row.recording,
            displayedSavedRoute: nil
        )
        applyRecordingEditorState(state)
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
        isPresentingRecordingInfoDismissChanges = false
        recordingInfoEditor = nil
        recordingInfoSyncState = nil
        recordingInfoTitle = ""
        recordingInfoNotes = ""
        recordingInfoStatsState = .unloaded
    }

    private func loadRecordingInfoStats() {
        guard let savedRecording = recordingInfoEditor?.savedRecording,
              recordingInfoStatsState != .loading else {
            return
        }
        recordingInfoStatsState = .loading
        Task {
            let state = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(
                        returning: loadRecordingInfoStatsFromRepository(
                            savedRecording: savedRecording,
                            repository: recordingRepository
                        )
                    )
                }
            }
            guard recordingInfoEditor?.savedRecording.id == savedRecording.id else {
                return
            }
            recordingInfoStatsState = state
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
        guard hasChanges else {
            dismissRecordingInfoEditor()
            return
        }

        let requestedTitle = recordingInfoTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedNotes = recordingInfoNotes
        Task {
            let result = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result {
                        try recordingRepository.updateSavedRecordingInfo(
                            userID: controller.user.id,
                            recording: editor.savedRecording,
                            requestedName: requestedTitle,
                            requestedNotes: requestedNotes
                        )
                    }
                    continuation.resume(returning: result)
                }
            }

            switch result {
            case .success:
                dismissRecordingInfoEditor()
                await controller.queueAutomaticActivitySync()
                await reloadLibrary()
            case .failure:
                showToast("Failed to update activity info")
            }
        }
    }

    private func recordingInfoSyncAction(for recording: SavedRouteRecording) -> RecordingInfoContextualAction? {
        let action = buildLibraryActivitySyncUIState(state: recordingInfoSyncState).action
        guard let action else { return nil }
        return RecordingInfoContextualAction(
            title: action.label,
            role: action == .disable ? .destructive : nil,
            confirmationCopy: action == .disable ? buildActivityDisableSyncDialogCopy() : nil
        ) {
            await performRecordingSyncAction(action, recording: recording)
        }
    }

    private func performRecordingSyncAction(_ action: LibraryActivitySyncAction, recording: SavedRouteRecording) async {
        do {
            guard try await controller.performActivitySyncAction(action, recording: recording) else {
                return
            }
            await reloadLibrary()
            recordingInfoSyncState = controller.activitySyncState(recording)
        } catch {
            return
        }
    }

    private func openCloudActivity(_ row: CloudOnlyActivityRow) async {
        do {
            try await controller.openCloudActivityInMemory(row)
        } catch {
            showToast(activityOpenFailureMessage(error))
        }
    }

    private func restoreRemoteActivity(_ row: CloudOnlyActivityRow) async {
        do {
            guard try await controller.restoreRemoteActivity(row) != nil else {
                return
            }
            await reloadLibrary()
            showToast("Activity restored")
        } catch {
            showToast(activityRestoreFailureMessage(error))
        }
    }

    private func openCloudPlan(_ row: CloudOnlyPlanRow) async {
        do {
            try await controller.openCloudPlanInMemory(row)
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func restoreCloudPlan(_ row: CloudOnlyPlanRow) async {
        do {
            _ = try await controller.restoreCloudPlan(row.summary)
            await reloadLibrary()
            showToast("Plan restored")
        } catch {
            showToast("Failed to restore plan")
        }
    }

    private func deleteRecording(_ row: LibraryRecordingRow) {
        pendingDeleteRecordingDialog = RecordingDeleteConfirmationState(row: row)
    }

    private func confirmDeleteRecording(_ row: LibraryRecordingRow, deleteCloudCopy: Bool) async {
        do {
            try await controller.deleteSavedRecording(row.recording, deleteCloudCopy: deleteCloudCopy)
            await reloadLibrary()
        } catch {
            showToast("Failed to delete activity")
        }
    }

    private func exportRecording(_ row: LibraryRecordingRow) {
        do {
            recordingExportDocument = try buildRecordingExportDocument(
                row.recording,
                repository: recordingRepository
            )
        } catch {
            showToast("GPX export failed.")
        }
    }

    private func handleCanvasExportComplete(_ exportDocument: ExportedCanvasDocument) {
        cleanupCanvasExportDocument(exportDocument)
        showToast("Exported \(exportDocument.fileName).")
    }

    private func cleanupCanvasExportDocument(_ exportDocument: ExportedCanvasDocument) {
        canvasExportDocument = nil
        cleanupExportParentDirectory(exportDocument.fileURL)
    }

    private func handleRecordingExportComplete(_ exportDocument: ExportedRecordingDocument) {
        cleanupRecordingExportDocument(exportDocument)
        showToast("Exported \(exportDocument.fileName).")
    }

    private func cleanupRecordingExportDocument(_ exportDocument: ExportedRecordingDocument) {
        recordingExportDocument = nil
        cleanupExportParentDirectory(exportDocument.fileURL)
    }

    private func cleanupExportParentDirectory(_ fileURL: URL) {
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    private func applyRecordingEditorState(_ state: (editor: RecordingInfoEditorSession, title: String, notes: String, statsState: RecordingInfoStatsState)) {
        recordingInfoEditor = state.editor
        recordingInfoTitle = state.title
        recordingInfoNotes = state.notes
        recordingInfoStatsState = state.statsState
    }

    private func showToast(_ message: String) {
        toastMessage = message
    }

    private func showSyncToast(_ message: String, isSuccess: Bool) {
        self.isSyncFeedbackSuccess = isSuccess
        syncFeedbackID += 1
        showToast(message)
    }
}


private func resolveLibraryActionErrorMessage(_ error: Error, fallback: String) -> String {
    resolveSavedCanvasActionErrorMessage(error, fallback: fallback)
}
