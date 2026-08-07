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
    let recordingGroups: [LibraryRegionGroup<LibraryRecordingRow>]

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
        self.savedCanvas = savedCanvas
        if overwriteDraftValues {
            title = savedCanvas.name
            notes = savedCanvas.notes
        }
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

private struct LibraryCanvasActionDialogState: Identifiable {
    let id = UUID()
    let canvas: SavedCanvas
    let copy: LibraryCanvasActionDialogCopy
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
    @State private var isLoading = false
    @State private var loadFailureMessage: String?
    @State private var content = LibraryLoadedContent.empty
    @State private var toastMessage: String?
    @State private var syncFeedbackID = 0
    @State private var isSyncFeedbackSuccess = false
    @State private var libraryReloadGeneration = 0
    @State private var lastHandledGeoJSONSyncChangeToken: Int64 = 0
    @State private var canvasInfoEditor = LibraryCanvasInfoEditorState()
    @State private var pendingDisableSyncDialog: LibraryCanvasActionDialogState?
    @State private var pendingDeleteCanvasDialog: LibraryCanvasActionDialogState?
    @State private var activeConflictDialog: LibraryCanvasConflictDialogState?
    @State private var recordingInfoEditor: RecordingInfoEditorSession?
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

    private var selectedTab: Binding<LibraryTab> {
        Binding(
            get: { LibraryTab(rawValue: selectedTabRawValue) ?? .activities },
            set: { selectedTabRawValue = $0.rawValue }
        )
    }

    private var reloadID: String {
        let offlineIDs = controller.offlineRegions.map(\.id).joined(separator: "|")
        return [
            controller.selectedMainMenuTab.rawValue,
            controller.user.id,
            controller.rootNavRegion?.id ?? "none",
            offlineIDs
        ].joined(separator: "#")
    }

    private var emptyMessage: String {
        loadFailureMessage ?? selectedTab.wrappedValue.emptyMessage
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

    var body: some View {
        LibraryScreenContentView(
            selectedTab: selectedTab,
            isLoading: isLoading,
            emptyMessage: emptyMessage,
            content: content,
            toastMessage: toastMessage,
            onCanvasOpenRequested: openCanvas,
            onCanvasExportRequested: openCanvasExportDialog,
            onCanvasInfoRequested: openCanvasInfoEditor,
            onCanvasDeleteRequested: deleteCanvas,
            onRecordingOpenRequested: openRecording,
            onRecordingTrackRequested: trackRecording,
            onRecordingExportRequested: exportRecording,
            onRecordingInfoRequested: openRecordingInfoEditor,
            onRecordingDeleteRequested: deleteRecording
        )
        .sensoryFeedback(isSyncFeedbackSuccess ? .success : .error, trigger: syncFeedbackID)
        .navigationTitle("Library")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Import") {
                    isPresentingImportPicker = true
                }
                .disabled(isLoading)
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
        .task(id: reloadID) {
            await reloadLibrary()
        }
        .task(id: controller.libraryNotice) {
            guard let notice = controller.libraryNotice else {
                return
            }
            showToast(notice)
            controller.consumeLibraryNotice()
        }
        .task(id: controller.geoJSONSyncChangeToken) {
            let token = controller.geoJSONSyncChangeToken
            guard token > 0,
                  token != lastHandledGeoJSONSyncChangeToken else {
                return
            }
            lastHandledGeoJSONSyncChangeToken = token
            await reloadLibrary()
        }
        .sheet(isPresented: Binding(
            get: { canvasInfoEditor.isPresenting },
            set: { if !$0 { requestCanvasInfoDismiss() } }
        )) {
            if let savedCanvas = canvasInfoEditor.savedCanvas {
                SavedCanvasInfoSheetView(
                    savedCanvas: savedCanvas,
                    title: $canvasInfoEditor.title,
                    notes: $canvasInfoEditor.notes,
                    requiresNonBlankTitle: canvasInfoEditor.target?.requiresNonBlankTitle == true,
                    stats: buildCanvasInfoStats(drawings: savedCanvas.drawings),
                    onCancel: cancelCanvasInfoDismiss,
                    onDismiss: requestCanvasInfoDismiss,
                    onApplyChanges: { try await applyCanvasInfoChanges() },
                    onEnableSyncRequested: { Task { await enableCanvasSync(savedCanvas) } },
                    onDisableSyncRequested: { requestDisableCanvasSync(savedCanvas) },
                    onRetrySyncRequested: { Task { await retryCanvasSync(savedCanvas) } },
                    onResolveSyncRequested: { requestConflictResolution(savedCanvas) },
                    onRefreshPublishState: { try await refreshPublishState(savedCanvas) },
                    onPublishRequested: { request in try await publishDocument(savedCanvas, request: request) },
                    onPatchPublishMetadata: { request in try await patchPublishMetadata(savedCanvas, request: request) },
                    onRebuildPublishedSnapshot: { try await rebuildPublishedSnapshot(savedCanvas) },
                    onUnpublishRequested: { try await unpublishDocument(savedCanvas) }
                )
                .alert(item: $pendingDisableSyncDialog) { state in
                    Alert(
                        title: Text(state.copy.title),
                        message: Text(state.copy.message),
                        primaryButton: .destructive(Text(state.copy.confirmLabel)) {
                            Task { await disableCanvasSync(state.canvas) }
                        },
                        secondaryButton: .cancel()
                    )
                }
            }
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
        .sheet(isPresented: isShowingLibraryCanvasSaveDialog) {
            CanvasSaveDialogView(
                canvasName: libraryCanvasSaveName,
                onDismiss: controller.dismissPendingLibraryCanvasNavigation,
                onConfirm: {
                    Task { await controller.savePendingLibraryCanvasNavigation() }
                }
            )
            .presentationDetents([.height(220)])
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
        .alert(item: $pendingDeleteCanvasDialog) { state in
            Alert(
                title: Text(state.copy.title),
                message: Text(state.copy.message),
                primaryButton: .destructive(Text(state.copy.confirmLabel)) {
                    Task { await confirmDeleteCanvas(state.canvas) }
                },
                secondaryButton: .cancel()
            )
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
            ForEach(Array(state.prompt.actions.enumerated()), id: \.offset) { _, action in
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
        libraryReloadGeneration += 1
        let reloadGeneration = libraryReloadGeneration
        isLoading = true
        loadFailureMessage = nil

        let userID = controller.user.id
        let availableRegionsRoot = controller.rootNavRegion
        let offlineRegions = controller.offlineRegions
        let localResult = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result {
                    try loadLocalLibraryContent(
                        userID: userID,
                        availableRegionsRoot: availableRegionsRoot,
                        offlineRegions: offlineRegions
                    )
                }
                continuation.resume(returning: result)
            }
        }

        guard !Task.isCancelled,
              reloadGeneration == libraryReloadGeneration else {
            return
        }

        switch localResult {
        case .success(let localLoad):
            content = localLoad.content
            refreshOpenCanvasInfoEditor()
            isLoading = false
            guard let reconciler = controller.geoJSONSyncCoordinator else {
                return
            }
            do {
                let reconcileUpdate = try await reconcileLibraryContent(
                    userID: userID,
                    regionLabelsByID: localLoad.regionLabelsByID,
                    reconciler: reconciler
                )
                guard !Task.isCancelled,
                      reloadGeneration == libraryReloadGeneration else {
                    return
                }
                content = LibraryLoadedContent(
                    canvasGroups: reconcileUpdate.canvasGroups,
                    recordingGroups: content.recordingGroups
                )
                refreshOpenCanvasInfoEditor()
                if let message = reconcileUpdate.reconcileResult.userMessage {
                    showToast(message)
                }
            } catch {
                guard !Task.isCancelled,
                      reloadGeneration == libraryReloadGeneration else {
                    return
                }
            }
        case .failure:
            content = .empty
            loadFailureMessage = "Couldn't load library right now."
            isLoading = false
        }
    }

    private func refreshOpenCanvasInfoEditor() {
        guard let canvasID = canvasInfoEditor.savedCanvas?.id else {
            return
        }
        guard let refreshedCanvas = content.canvasGroups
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
        requestRecordingOpen(row, startTrackingOnDisplay: false)
    }

    private func trackRecording(_ row: LibraryRecordingRow) {
        requestRecordingOpen(row, startTrackingOnDisplay: true)
    }

    private func requestRecordingOpen(_ row: LibraryRecordingRow, startTrackingOnDisplay: Bool) {
        controller.requestLibraryRecordingOpen(
            row.recording,
            startTrackingOnDisplay: startTrackingOnDisplay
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
                await reloadLibrary()
                showToast(outcome.successMessage(activeRegionID: nil))
            }
        } catch {
            showToast(sharedMapImportErrorMessage(error, kind: route.kind))
        }
    }

    private func openCanvasExportDialog(_ row: LibraryCanvasRow) {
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
        pendingDeleteCanvasDialog = LibraryCanvasActionDialogState(
            canvas: row.canvas,
            copy: buildLibraryDeleteCanvasDialogCopy(canvas: row.canvas)
        )
    }

    private func requestDisableCanvasSync(_ savedCanvas: SavedCanvas) {
        pendingDisableSyncDialog = LibraryCanvasActionDialogState(
            canvas: savedCanvas,
            copy: buildLibraryDisableSyncDialogCopy(canvas: savedCanvas)
        )
    }

    private func requestConflictResolution(_ savedCanvas: SavedCanvas) {
        guard let prompt = buildLibraryCanvasSyncUIState(canvas: savedCanvas).conflictPrompt else {
            return
        }
        activeConflictDialog = LibraryCanvasConflictDialogState(canvas: savedCanvas, prompt: prompt)
    }

    private func enableCanvasSync(_ savedCanvas: SavedCanvas) async {
        guard let coordinator = controller.geoJSONSyncCoordinator else {
            showSyncToast("Couldn't enable sync right now.", isSuccess: false)
            return
        }
        do {
            guard let updatedCanvas = try await coordinator.enableSync(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) else {
                showSyncToast("Couldn't enable sync right now.", isSuccess: false)
                return
            }
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryEnableSyncSuccessMessage(canvas: savedCanvas), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't enable sync right now."), isSuccess: false)
        }
    }

    private func disableCanvasSync(_ savedCanvas: SavedCanvas) async {
        pendingDisableSyncDialog = nil
        guard let coordinator = controller.geoJSONSyncCoordinator else {
            showSyncToast("Couldn't disable sync right now.", isSuccess: false)
            return
        }
        do {
            guard let updatedCanvas = try await coordinator.disableSync(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) else {
                showSyncToast("Couldn't disable sync right now.", isSuccess: false)
                return
            }
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryDisableSyncSuccessMessage(canvas: savedCanvas), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't disable sync right now."), isSuccess: false)
        }
    }

    private func retryCanvasSync(_ savedCanvas: SavedCanvas) async {
        guard let coordinator = controller.geoJSONSyncCoordinator else {
            showSyncToast("Couldn't sync this plan right now.", isSuccess: false)
            return
        }
        do {
            guard let updatedCanvas = try await coordinator.retrySync(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) else {
                showSyncToast("Couldn't sync this plan right now.", isSuccess: false)
                return
            }
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryRetrySyncSuccessMessage(), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't sync this plan right now."), isSuccess: false)
        }
    }

    private func resolveCanvasConflict(_ savedCanvas: SavedCanvas, action: GeoJSONSyncConflictAction) async {
        activeConflictDialog = nil
        guard let coordinator = controller.geoJSONSyncCoordinator else {
            showSyncToast("Couldn't resolve sync right now.", isSuccess: false)
            return
        }
        do {
            guard let updatedCanvas = try await coordinator.resolveConflict(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id,
                action: action
            ) else {
                showSyncToast("Couldn't resolve sync right now.", isSuccess: false)
                return
            }
            canvasInfoEditor.apply(updatedCanvas)
            showSyncToast(buildLibraryConflictResolutionSuccessMessage(action: action), isSuccess: true)
        } catch {
            showSyncToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't resolve sync right now."), isSuccess: false)
        }
    }

    private func confirmDeleteCanvas(_ savedCanvas: SavedCanvas) async {
        pendingDeleteCanvasDialog = nil
        do {
            try await controller.deleteSavedCanvas(savedCanvas)
            if canvasInfoEditor.savedCanvas?.id == savedCanvas.id {
                dismissCanvasInfoEditor()
            }
            await reloadLibrary()
            showToast(buildLibraryDeleteCanvasSuccessMessage(canvas: savedCanvas))
        } catch {
            showToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't delete this plan right now."))
        }
    }

    private func refreshPublishState(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        guard let publishController = controller.canvasPublishController else {
            throw LibraryFeatureUnavailableError()
        }
        let updatedCanvas = try await publishController.refreshPublishState(savedCanvas: savedCanvas)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func publishDocument(
        _ savedCanvas: SavedCanvas,
        request: GeoJSONPublishUpsertRequest
    ) async throws -> SavedCanvas {
        guard let publishController = controller.canvasPublishController else {
            throw LibraryFeatureUnavailableError()
        }
        let updatedCanvas = try await publishController.publishDocument(savedCanvas: savedCanvas, request: request)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func patchPublishMetadata(
        _ savedCanvas: SavedCanvas,
        request: GeoJSONPublishMetadataPatchRequest
    ) async throws -> SavedCanvas {
        guard let publishController = controller.canvasPublishController else {
            throw LibraryFeatureUnavailableError()
        }
        let updatedCanvas = try await publishController.patchPublishMetadata(savedCanvas: savedCanvas, request: request)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func rebuildPublishedSnapshot(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        guard let publishController = controller.canvasPublishController else {
            throw LibraryFeatureUnavailableError()
        }
        let updatedCanvas = try await publishController.rebuildPublishedSnapshot(savedCanvas: savedCanvas)
        canvasInfoEditor.apply(updatedCanvas, overwriteDraftValues: true)
        await reloadLibrary()
        return updatedCanvas
    }

    private func unpublishDocument(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        guard let publishController = controller.canvasPublishController else {
            throw LibraryFeatureUnavailableError()
        }
        let updatedCanvas = try await publishController.unpublishDocument(savedCanvas: savedCanvas)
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

    private func openRecordingInfoEditor(_ row: LibraryRecordingRow) {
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
                await reloadLibrary()
            case .failure:
                showToast("Failed to update activity info")
            }
        }
    }

    private func deleteRecording(_ row: LibraryRecordingRow) {
        Task {
            let result = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let result = Result {
                        try recordingRepository.deleteSavedRecording(
                            userID: controller.user.id,
                            recording: row.recording
                        )
                    }
                    continuation.resume(returning: result)
                }
            }

            switch result {
            case .success:
                await reloadLibrary()
            case .failure:
                showToast("Failed to delete activity")
            }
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


private struct LibraryFeatureUnavailableError: LocalizedError {
    var errorDescription: String? {
        "Cloud features unavailable right now."
    }
}

private func resolveLibraryActionErrorMessage(_ error: Error, fallback: String) -> String {
    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || message == "The operation could not be completed." {
        return fallback
    }
    return message
}
