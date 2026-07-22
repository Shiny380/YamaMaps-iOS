import Foundation
import SwiftUI
import UniformTypeIdentifiers

enum LibraryTab: String, CaseIterable, Equatable {
    case activities
    case plans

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
    LibraryTab(rawValue: savedKey ?? "")?.rawValue ?? LibraryTab.activities.rawValue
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
    var isPresentingDismissChanges = false

    var target: CanvasInfoEditorTarget? {
        savedCanvas.map(CanvasInfoEditorTarget.savedCanvas)
    }

    mutating func open(_ savedCanvas: SavedCanvas) {
        self.savedCanvas = savedCanvas
        title = savedCanvas.name
        notes = savedCanvas.notes
        isPresenting = true
    }

    mutating func dismiss() {
        isPresenting = false
        savedCanvas = nil
        title = ""
        notes = ""
        isPresentingDismissChanges = false
    }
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
    @State private var canvasInfoEditor = LibraryCanvasInfoEditorState()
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
        .navigationTitle("Library")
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
        .sheet(isPresented: $canvasInfoEditor.isPresenting) {
            CanvasInfoEditorView(
                confirmLabel: canvasInfoConfirmLabel(
                    target: canvasInfoEditor.target,
                    currentCanvasName: nil,
                    currentCanvasNotes: "",
                    title: canvasInfoEditor.title,
                    notes: canvasInfoEditor.notes
                ),
                requiresNonBlankTitle: canvasInfoEditor.target?.requiresNonBlankTitle == true,
                title: $canvasInfoEditor.title,
                notes: $canvasInfoEditor.notes,
                onDismiss: requestCanvasInfoDismiss,
                onConfirm: confirmCanvasInfo
            )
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
        .sheet(isPresented: isShowingLibraryCanvasSaveDialog) {
            CanvasSaveDialogView(
                canvasName: libraryCanvasSaveName,
                onDismiss: controller.dismissPendingLibraryCanvasNavigation,
                onConfirm: controller.savePendingLibraryCanvasNavigation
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
                controller.confirmPendingLibraryCanvasCloseSave()
            }
        } message: {
            Text("Current draft has unsaved changes. Save before closing it?")
        }
        .alert("Save changes?", isPresented: $canvasInfoEditor.isPresentingDismissChanges) {
            Button("Cancel", role: .cancel) {}
            Button("Discard", role: .destructive) {
                dismissCanvasInfoEditor()
            }
            Button("Save") {
                confirmCanvasInfo()
            }
            .disabled(!canConfirmCanvasInfo(target: canvasInfoEditor.target, title: canvasInfoEditor.title))
        } message: {
            Text("Canvas info has unsaved changes. Save before closing?")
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
            try? await Task.sleep(for: .seconds(2.5))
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
        let result = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result {
                    try loadLibraryContent(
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

        switch result {
        case .success(let loadedContent):
            content = loadedContent
        case .failure:
            content = .empty
            loadFailureMessage = "Couldn't load library right now."
        }
        isLoading = false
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
        if hasCanvasInfoChanges(
            target: canvasInfoEditor.target,
            currentCanvasName: nil,
            currentCanvasNotes: "",
            title: canvasInfoEditor.title,
            notes: canvasInfoEditor.notes
        ) {
            canvasInfoEditor.isPresentingDismissChanges = true
        } else {
            dismissCanvasInfoEditor()
        }
    }

    private func dismissCanvasInfoEditor() {
        canvasInfoEditor.dismiss()
    }

    private func confirmCanvasInfo() {
        guard canConfirmCanvasInfo(target: canvasInfoEditor.target, title: canvasInfoEditor.title),
              let savedCanvas = canvasInfoEditor.savedCanvas else {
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
            let result = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let repository = CanvasRepository()
                    let result = Result {
                        try repository.saveCanvas(
                            userID: controller.user.id,
                            regionID: savedCanvas.regionID,
                            canvasID: savedCanvas.id,
                            name: requestedTitle,
                            notes: requestedNotes,
                            drawings: savedCanvas.drawings
                        )
                    }
                    continuation.resume(returning: result)
                }
            }

            switch result {
            case .success:
                dismissCanvasInfoEditor()
                await reloadLibrary()
            case .failure:
                showToast("Failed to update plan info")
            }
        }
    }

    private func deleteCanvas(_ row: LibraryCanvasRow) {
        Task {
            let result = await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    let repository = CanvasRepository()
                    let result = Result {
                        try repository.deleteCanvas(
                            userID: controller.user.id,
                            regionID: row.canvas.regionID,
                            canvasID: row.canvas.id
                        )
                    }
                    continuation.resume(returning: result)
                }
            }

            switch result {
            case .success:
                await reloadLibrary()
            case .failure:
                showToast("Failed to delete plan")
            }
        }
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
}
