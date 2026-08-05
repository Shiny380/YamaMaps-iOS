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

enum LibraryPublishAction {
    case load
    case publish
    case applyMetadata
    case rebuild
    case unpublish
}

private enum LibraryPublishSectionState {
    case unavailable
    case loading
    case ready
    case error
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
                LibraryCanvasInfoSheetView(
                    savedCanvas: savedCanvas,
                    title: $canvasInfoEditor.title,
                    notes: $canvasInfoEditor.notes,
                    requiresNonBlankTitle: canvasInfoEditor.target?.requiresNonBlankTitle == true,
                    stats: buildCanvasInfoStats(drawings: savedCanvas.drawings),
                    onCancel: cancelCanvasInfoDismiss,
                    onDismiss: requestCanvasInfoDismiss,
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

        guard !Task.isCancelled else {
            return
        }

        switch localResult {
        case .success(let localLoad):
            content = localLoad.content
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
                guard !Task.isCancelled else {
                    return
                }
                content = LibraryLoadedContent(
                    canvasGroups: reconcileUpdate.canvasGroups,
                    recordingGroups: content.recordingGroups
                )
                if let message = reconcileUpdate.reconcileResult.userMessage {
                    showToast(message)
                }
            } catch {
                guard !Task.isCancelled else {
                    return
                }
            }
        case .failure:
            content = .empty
            loadFailureMessage = "Couldn't load library right now."
            isLoading = false
        }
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
        guard canConfirmCanvasInfo(target: canvasInfoEditor.target, title: canvasInfoEditor.title),
              let savedCanvas = canvasInfoEditor.savedCanvas,
              let coordinator = controller.geoJSONSyncCoordinator else {
            return
        }

        let hasChanges = hasCanvasInfoChanges(
            target: canvasInfoEditor.target,
            currentCanvasName: nil,
            currentCanvasNotes: "",
            title: canvasInfoEditor.title,
            notes: canvasInfoEditor.notes
        )
        guard hasChanges else {
            dismissCanvasInfoEditor()
            return
        }

        let requestedTitle = canvasInfoEditor.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let requestedNotes = canvasInfoEditor.notes
        Task {
            do {
                let updatedCanvas = try await coordinator.saveCanvasAndScheduleSync(
                    userID: controller.user.id,
                    regionID: savedCanvas.regionID,
                    canvasID: savedCanvas.id,
                    name: requestedTitle,
                    notes: requestedNotes,
                    drawings: savedCanvas.drawings
                )
                canvasInfoEditor.apply(updatedCanvas)
                dismissCanvasInfoEditor()
                await reloadLibrary()
            } catch {
                showToast(resolveLibraryActionErrorMessage(error, fallback: "Couldn't update plan info right now."))
            }
        }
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
            guard try await coordinator.enableSync(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) != nil else {
                showSyncToast("Couldn't enable sync right now.", isSuccess: false)
                return
            }
            dismissCanvasInfoEditor()
            await reloadLibrary()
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
            guard try await coordinator.disableSync(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) != nil else {
                showSyncToast("Couldn't disable sync right now.", isSuccess: false)
                return
            }
            dismissCanvasInfoEditor()
            await reloadLibrary()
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
            guard try await coordinator.retrySync(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id
            ) != nil else {
            showSyncToast("Couldn't sync this plan right now.", isSuccess: false)
                return
            }
            dismissCanvasInfoEditor()
            await reloadLibrary()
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
            guard try await coordinator.resolveConflict(
                userID: controller.user.id,
                regionID: savedCanvas.regionID,
                canvasID: savedCanvas.id,
                action: action
            ) != nil else {
                showSyncToast("Couldn't resolve sync right now.", isSuccess: false)
                return
            }
            dismissCanvasInfoEditor()
            await reloadLibrary()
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


private struct LibraryCanvasInfoSheetView: View {
    let savedCanvas: SavedCanvas
    @Binding var title: String
    @Binding var notes: String
    let requiresNonBlankTitle: Bool
    let stats: [CanvasInfoStatItem]
    let onCancel: () -> Void
    let onDismiss: () -> Void
    let onEnableSyncRequested: () -> Void
    let onDisableSyncRequested: () -> Void
    let onRetrySyncRequested: () -> Void
    let onResolveSyncRequested: () -> Void
    let onRefreshPublishState: () async throws -> SavedCanvas
    let onPublishRequested: (GeoJSONPublishUpsertRequest) async throws -> SavedCanvas
    let onPatchPublishMetadata: (GeoJSONPublishMetadataPatchRequest) async throws -> SavedCanvas
    let onRebuildPublishedSnapshot: () async throws -> SavedCanvas
    let onUnpublishRequested: () async throws -> SavedCanvas

    @State private var publishSectionState: LibraryPublishSectionState = .ready
    @State private var activePublishAction: LibraryPublishAction?
    @State private var publishErrorMessage: String?
    @State private var isPresentingPublishDialog = false
    @State private var isEditingPublishMetadata = false
    @State private var editablePublishedTitle = ""
    @State private var editablePublishedDescription = ""
    @State private var editablePublishedVisibility: GeoJSONPublishedVisibility = .public
    @FocusState private var canvasInfoFocusedField: CanvasInfoDetailsField?
    @FocusState private var publishMetadataFocusedField: LibraryPublishedMetadataField?

    private var isTitleMissing: Bool {
        requiresNonBlankTitle && title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasChanges: Bool {
        savedCanvas.name.trimmingCharacters(in: .whitespacesAndNewlines) != title.trimmingCharacters(in: .whitespacesAndNewlines) ||
            savedCanvas.notes.trimmingCharacters(in: .whitespacesAndNewlines) != notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var publishStatusMessage: String? {
        switch publishSectionState {
        case .unavailable:
            return "Enable private sync before publishing this plan."
        case .loading:
            return "Loading publish status..."
        case .ready:
            return nil
        case .error:
            return publishErrorMessage ?? "Couldn't load publish status right now."
        }
    }

    private var syncState: LibraryCanvasSyncUIState {
        buildLibraryCanvasSyncUIState(canvas: savedCanvas)
    }

    private var canManagePublish: Bool {
        savedCanvas.syncEnabled || savedCanvas.cloud.canRestoreDeletedCloudDocument || savedCanvas.publish.isPublished
    }

    private var publishMetadataKey: String {
        [
            savedCanvas.publish.publishedTitle ?? "",
            savedCanvas.publish.publishedDescription ?? "",
            savedCanvas.publish.publishedVisibility?.rawValue ?? "",
            savedCanvas.publish.publishedUpdatedAt ?? "",
            savedCanvas.publish.publishedSourceVersion.map(String.init) ?? "",
            savedCanvas.publish.publishedModerationStatus ?? ""
        ].joined(separator: "|")
    }

    var body: some View {
        NavigationStack {
            Form {
                CanvasInfoDetailsSectionView(
                    title: $title,
                    notes: $notes,
                    requiresNonBlankTitle: requiresNonBlankTitle,
                    focusedField: $canvasInfoFocusedField
                )

                CanvasInfoStatsSectionView(stats: stats)

                LibraryCanvasSyncSectionView(
                    savedCanvas: savedCanvas,
                    syncState: syncState,
                    onEnableSyncRequested: onEnableSyncRequested,
                    onDisableSyncRequested: onDisableSyncRequested,
                    onRetrySyncRequested: onRetrySyncRequested,
                    onResolveSyncRequested: onResolveSyncRequested
                )

                LibraryCanvasPublishSectionView(
                    savedCanvas: savedCanvas,
                    publishSectionState: publishSectionState,
                    activePublishAction: activePublishAction,
                    publishStatusMessage: publishStatusMessage,
                    canManagePublish: canManagePublish,
                    isEditingPublishMetadata: $isEditingPublishMetadata,
                    editablePublishedTitle: $editablePublishedTitle,
                    editablePublishedDescription: $editablePublishedDescription,
                    editablePublishedVisibility: $editablePublishedVisibility,
                    publishMetadataFocusedField: $publishMetadataFocusedField,
                    canApplyPublishMetadata: canApplyPublishMetadata,
                    onApplyPublishMetadata: { Task { await applyPublishMetadata() } },
                    onCancelEditingPublishMetadata: {
                        isEditingPublishMetadata = false
                        syncPublishEditorState()
                    },
                    onBeginEditingPublishMetadata: { isEditingPublishMetadata = true },
                    onRebuildPublishedSnapshot: { Task { await rebuildPublishedSnapshot() } },
                    onUnpublishRequested: { Task { await unpublish() } },
                    onPublishRequested: { isPresentingPublishDialog = true }
                )
            }
            .navigationTitle("Canvas info")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        canvasInfoFocusedField = nil
                        publishMetadataFocusedField = nil
                    }
                }
                if hasChanges {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", action: onCancel)
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: onDismiss)
                        .disabled(isTitleMissing)
                }
            }
            .task(id: [savedCanvas.id, savedCanvas.cloud.cloudDocumentID ?? "", savedCanvas.cloud.restorableCloudDocumentID ?? "", savedCanvas.publish.publishedDocumentID ?? "", savedCanvas.publish.publishedSlug ?? ""].joined(separator: "|")) {
                syncPublishEditorState()
                guard shouldAutoRefreshPublishState(canvas: savedCanvas), activePublishAction == nil else {
                    publishSectionState = canManagePublish ? .ready : .unavailable
                    publishErrorMessage = nil
                    return
                }
                await refreshPublishStatus()
            }
            .sheet(isPresented: $isPresentingPublishDialog) {
                LibraryInitialPublishDialog(
                    initialTitle: savedCanvas.name,
                    initialDescription: savedCanvas.notes,
                    enabled: activePublishAction == nil,
                    onDismiss: { isPresentingPublishDialog = false },
                    onConfirm: { title, description, visibility in
                        Task {
                            await publish(
                                request: GeoJSONPublishUpsertRequest(
                                    title: title,
                                    description: description,
                                    visibility: visibility
                                )
                            )
                        }
                    }
                )
            }
        }
    }

    private var canApplyPublishMetadata: Bool {
        guard activePublishAction == nil else {
            return false
        }
        let trimmedTitle = editablePublishedTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty else {
            return false
        }
        return trimmedTitle != (savedCanvas.publish.publishedTitle ?? "") ||
            editablePublishedDescription != (savedCanvas.publish.publishedDescription ?? "") ||
            editablePublishedVisibility != savedCanvas.publish.publishedVisibility
    }

    private func syncPublishEditorState() {
        editablePublishedTitle = savedCanvas.publish.publishedTitle ?? ""
        editablePublishedDescription = savedCanvas.publish.publishedDescription ?? ""
        editablePublishedVisibility = savedCanvas.publish.publishedVisibility ?? .public
    }

    private func refreshPublishStatus() async {
        publishSectionState = .loading
        publishErrorMessage = nil
        do {
            _ = try await onRefreshPublishState()
            publishSectionState = .ready
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveLibraryActionErrorMessage(error, fallback: "Couldn't load publish status right now.")
        }
    }

    private func publish(request: GeoJSONPublishUpsertRequest) async {
        activePublishAction = .publish
        publishErrorMessage = nil
        do {
            _ = try await onPublishRequested(request)
            publishSectionState = .ready
            isPresentingPublishDialog = false
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveLibraryActionErrorMessage(error, fallback: "Couldn't publish this plan right now.")
        }
        activePublishAction = nil
    }

    private func applyPublishMetadata() async {
        activePublishAction = .applyMetadata
        publishErrorMessage = nil
        do {
            let request = try GeoJSONPublishMetadataPatchRequest(
                title: editablePublishedTitle.trimmingCharacters(in: .whitespacesAndNewlines),
                description: editablePublishedDescription,
                visibility: editablePublishedVisibility
            )
            _ = try await onPatchPublishMetadata(request)
            publishSectionState = .ready
            isEditingPublishMetadata = false
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveLibraryActionErrorMessage(error, fallback: "Couldn't update published metadata right now.")
        }
        activePublishAction = nil
    }

    private func rebuildPublishedSnapshot() async {
        activePublishAction = .rebuild
        publishErrorMessage = nil
        do {
            _ = try await onRebuildPublishedSnapshot()
            publishSectionState = .ready
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveLibraryActionErrorMessage(error, fallback: "Couldn't republish new version right now.")
        }
        activePublishAction = nil
    }

    private func unpublish() async {
        activePublishAction = .unpublish
        publishErrorMessage = nil
        do {
            _ = try await onUnpublishRequested()
            publishSectionState = .ready
            isEditingPublishMetadata = false
        } catch {
            publishSectionState = .error
            publishErrorMessage = resolveLibraryActionErrorMessage(error, fallback: "Couldn't unpublish this plan right now.")
        }
        activePublishAction = nil
    }

}

private struct LibrarySectionActionButton: View {
    let title: String
    let role: ButtonRole?
    let isEnabled: Bool
    let action: () -> Void

    init(
        _ title: String,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.role = role
        self.isEnabled = isEnabled
        self.action = action
    }

    var body: some View {
        Button(title, role: role, action: action)
            .disabled(!isEnabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct LibraryCanvasSyncSectionView: View {
    let savedCanvas: SavedCanvas
    let syncState: LibraryCanvasSyncUIState
    let onEnableSyncRequested: () -> Void
    let onDisableSyncRequested: () -> Void
    let onRetrySyncRequested: () -> Void
    let onResolveSyncRequested: () -> Void

    var body: some View {
        Section {
            Text(buildLibraryCanvasSyncDetailMessage(canvas: savedCanvas))
                .font(.footnote)
                .foregroundStyle(.secondary)
            if let metaLine = buildLibraryCanvasSyncMetaLine(canvas: savedCanvas) {
                Text(metaLine)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if savedCanvas.publish.isPublished && !savedCanvas.syncEnabled {
                Text("Published copy may still be live.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            if !savedCanvas.syncEnabled {
                LibrarySectionActionButton(savedCanvas.cloud.canRestoreDeletedCloudDocument ? "Restore sync" : "Enable sync", action: onEnableSyncRequested)
            } else {
                LibrarySectionActionButton("Disable sync", role: .destructive, action: onDisableSyncRequested)
            }
            if syncState.retryAvailable {
                LibrarySectionActionButton(syncState.badge == .dirty ? "Sync now" : "Retry sync", action: onRetrySyncRequested)
            }
            if syncState.conflictPrompt != nil {
                LibrarySectionActionButton("Review sync options", action: onResolveSyncRequested)
            }
        } header: {
            HStack {
                Text("Cloud sync")
                Spacer()
                LibraryCanvasSyncBadgeView(sync: syncState)
            }
        }
    }
}

private enum LibraryPublishedMetadataField: Hashable {
    case title
    case description
}

private struct LibraryPublishedMetadataEditorView: View {
    @Binding var title: String
    @Binding var description: String
    @Binding var visibility: GeoJSONPublishedVisibility
    @FocusState.Binding var focusedField: LibraryPublishedMetadataField?

    var body: some View {
        Text("Published copy")
            .font(.subheadline.weight(.semibold))
        TextField("Published title", text: $title)
            .focused($focusedField, equals: .title)
        TextField("Published description", text: $description, axis: .vertical)
            .focused($focusedField, equals: .description)
            .lineLimit(3, reservesSpace: true)
        LibraryPublishVisibilitySelector(selection: $visibility)
            .onAppear {
                focusedField = .title
            }
    }
}

private struct LibraryPublishedMetadataSummaryView: View {
    let savedCanvas: SavedCanvas

    var body: some View {
        libraryPublishSummaryRow(label: "Title", value: savedCanvas.publish.publishedTitle, emptyValue: "No title")
        libraryPublishSummaryRow(label: "Description", value: savedCanvas.publish.publishedDescription, emptyValue: "No description")
        libraryPublishSummaryRow(
            label: "Visibility",
            value: savedCanvas.publish.publishedVisibility.map(libraryPublishVisibilityTitle),
            emptyValue: "Unknown"
        )
    }
}

private struct LibraryPublishedMetadataStatusView: View {
    let savedCanvas: SavedCanvas

    var body: some View {
        if let moderation = savedCanvas.publish.publishedModerationStatus?.trimmingCharacters(in: .whitespacesAndNewlines), !moderation.isEmpty {
            libraryPublishSummaryRow(label: "Moderation", value: moderation.capitalized, emptyValue: "Unknown")
        }
        if let snapshot = buildPublishedVersionSummary(
            sourceVersion: savedCanvas.publish.publishedSourceVersion,
            localCloudVersion: savedCanvas.cloud.cloudVersion
        ) {
            libraryPublishSummaryRow(label: "Snapshot", value: snapshot, emptyValue: "")
        }
        if let sizeLabel = libraryDocumentSizeString(savedCanvas.publish.publishedSizeBytes) {
            libraryPublishSummaryRow(label: "Size", value: sizeLabel, emptyValue: "")
        }
        if let updatedAt = formatLibraryPublishedDateTime(savedCanvas.publish.publishedUpdatedAt) {
            libraryPublishSummaryRow(label: "Updated", value: updatedAt, emptyValue: "")
        }
    }
}

private struct LibraryPublishedManagementActionsView: View {
    let savedCanvas: SavedCanvas
    let activePublishAction: LibraryPublishAction?
    let isEditingPublishMetadata: Bool
    let canApplyPublishMetadata: Bool
    let onApplyPublishMetadata: () -> Void
    let onCancelEditingPublishMetadata: () -> Void
    let onBeginEditingPublishMetadata: () -> Void
    let onRebuildPublishedSnapshot: () -> Void
    let onUnpublishRequested: () -> Void

    var body: some View {
        if isEditingPublishMetadata {
            LibrarySectionActionButton("Apply metadata", isEnabled: canApplyPublishMetadata, action: onApplyPublishMetadata)
            LibrarySectionActionButton("Cancel editing", role: .cancel, action: onCancelEditingPublishMetadata)
        } else {
            LibrarySectionActionButton("Edit published metadata", action: onBeginEditingPublishMetadata)
        }
        LibrarySectionActionButton(
            "Republish new version",
            isEnabled: canRebuildPublishedSnapshot(canvas: savedCanvas) && activePublishAction == nil,
            action: onRebuildPublishedSnapshot
        )
        LibrarySectionActionButton(
            "Unpublish",
            role: .destructive,
            isEnabled: activePublishAction == nil,
            action: onUnpublishRequested
        )
    }
}

private struct LibraryCanvasPublishSectionView: View {
    let savedCanvas: SavedCanvas
    let publishSectionState: LibraryPublishSectionState
    let activePublishAction: LibraryPublishAction?
    let publishStatusMessage: String?
    let canManagePublish: Bool
    @Binding var isEditingPublishMetadata: Bool
    @Binding var editablePublishedTitle: String
    @Binding var editablePublishedDescription: String
    @Binding var editablePublishedVisibility: GeoJSONPublishedVisibility
    @FocusState.Binding var publishMetadataFocusedField: LibraryPublishedMetadataField?
    let canApplyPublishMetadata: Bool
    let onApplyPublishMetadata: () -> Void
    let onCancelEditingPublishMetadata: () -> Void
    let onBeginEditingPublishMetadata: () -> Void
    let onRebuildPublishedSnapshot: () -> Void
    let onUnpublishRequested: () -> Void
    let onPublishRequested: () -> Void

    var body: some View {
        Section("Publish") {
            if let publishStatusMessage {
                Text(publishStatusMessage)
                    .font(.footnote)
                    .foregroundStyle(publishSectionState == .error ? .red : .secondary)
            }
            if activePublishAction == .load {
                ProgressView()
            }
            if canManagePublish {
                if savedCanvas.publish.isPublished {
                    if isEditingPublishMetadata {
                        LibraryPublishedMetadataEditorView(
                            title: $editablePublishedTitle,
                            description: $editablePublishedDescription,
                            visibility: $editablePublishedVisibility,
                            focusedField: $publishMetadataFocusedField
                        )
                    } else {
                        LibraryPublishedMetadataSummaryView(savedCanvas: savedCanvas)
                    }
                    LibraryPublishedMetadataStatusView(savedCanvas: savedCanvas)
                    LibraryPublishedManagementActionsView(
                        savedCanvas: savedCanvas,
                        activePublishAction: activePublishAction,
                        isEditingPublishMetadata: isEditingPublishMetadata,
                        canApplyPublishMetadata: canApplyPublishMetadata,
                        onApplyPublishMetadata: onApplyPublishMetadata,
                        onCancelEditingPublishMetadata: onCancelEditingPublishMetadata,
                        onBeginEditingPublishMetadata: onBeginEditingPublishMetadata,
                        onRebuildPublishedSnapshot: onRebuildPublishedSnapshot,
                        onUnpublishRequested: onUnpublishRequested
                    )
                } else {
                    LibrarySectionActionButton("Publish", isEnabled: activePublishAction == nil, action: onPublishRequested)
                }
            }
            if let activePublishAction, activePublishAction != .load {
                Text(libraryPublishActionProgressMessage(activePublishAction))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct LibraryPublishVisibilitySelector: View {
    @Binding var selection: GeoJSONPublishedVisibility

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Visibility")
                .font(.subheadline.weight(.semibold))
            ForEach(libraryPublishVisibilityOptions()) { option in
                Button {
                    selection = option.visibility
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: selection == option.visibility ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(.tint)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(option.title)
                                .foregroundStyle(.primary)
                            Text(option.description)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

@ViewBuilder
private func libraryPublishSummaryRow(label: String, value: String?, emptyValue: String) -> some View {
    LabeledContent(label) {
        SelectableTextView(
            text: value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? value! : emptyValue,
            textAlignment: .right
        )
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

private struct LibraryInitialPublishDialog: View {
    private enum Field {
        case title
        case description
    }

    let initialTitle: String
    let initialDescription: String
    let enabled: Bool
    let onDismiss: () -> Void
    let onConfirm: (_ title: String, _ description: String, _ visibility: GeoJSONPublishedVisibility) -> Void

    @State private var title: String
    @State private var description: String
    @State private var visibility: GeoJSONPublishedVisibility = .public
    @FocusState private var focusedField: Field?

    init(
        initialTitle: String,
        initialDescription: String,
        enabled: Bool,
        onDismiss: @escaping () -> Void,
        onConfirm: @escaping (_ title: String, _ description: String, _ visibility: GeoJSONPublishedVisibility) -> Void
    ) {
        self.initialTitle = initialTitle
        self.initialDescription = initialDescription
        self.enabled = enabled
        self.onDismiss = onDismiss
        self.onConfirm = onConfirm
        _title = State(initialValue: initialTitle)
        _description = State(initialValue: initialDescription)
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $title)
                    .focused($focusedField, equals: .title)
                TextField("Description", text: $description, axis: .vertical)
                    .focused($focusedField, equals: .description)
                    .lineLimit(3, reservesSpace: true)
                LibraryPublishVisibilitySelector(selection: $visibility)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Publish plan")
            .onAppear {
                focusedField = .title
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        focusedField = nil
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Publish") {
                        onConfirm(title.trimmingCharacters(in: .whitespacesAndNewlines), description, visibility)
                    }
                    .disabled(!enabled || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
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
