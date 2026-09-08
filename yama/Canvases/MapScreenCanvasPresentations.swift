import Observation
import SwiftUI

struct MapScreenCanvasPresentationsModifier: ViewModifier {
    let coordinator: MapScreenCanvasCoordinator
    let actionDockSide: MapActionDockSide
    let planRows: [LibraryPlanRow]
    let onCloudPlanOpenRequested: (CloudOnlyPlanRow) async -> Void
    let onCloudPlanRestoreRequested: (CloudOnlyPlanRow) async -> Void

    func body(content: Content) -> some View {
        @Bindable var coordinator = coordinator

        content
            .sheet(isPresented: $coordinator.presentationState.isPresentingCanvasPicker) {
                CanvasPickerSheetView(
                    rows: planRows,
                    currentCanvasID: coordinator.currentCanvasSourceID(),
                    regionName: coordinator.context.activeRegionName,
                    hasWipCanvas: coordinator.hasCurrentDraftCanvas(),
                    onDismiss: coordinator.dismissCanvasPicker,
                    onNewCanvas: coordinator.createNewCanvas,
                    onOpenWipCanvas: coordinator.reopenCurrentDraftCanvas,
                    onImport: coordinator.openCanvasImportPicker,
                    onCanvasSelected: coordinator.openSavedCanvas,
                    onCanvasExportRequested: coordinator.openSavedCanvasExport,
                    onCanvasInfoRequested: coordinator.openSavedCanvasInfo,
                    onCanvasDeleteRequested: coordinator.deleteSavedCanvas,
                    onCloudPlanOpenRequested: onCloudPlanOpenRequested,
                    onCloudPlanRestoreRequested: onCloudPlanRestoreRequested,
                    isShowingCanvasInfo: Binding(
                        get: {
                            coordinator.presentationState.infoEditor.isPresenting &&
                                isSavedCanvasInfoEditor(coordinator.presentationState.infoEditor.target)
                        },
                        set: { if !$0 { coordinator.requestCanvasInfoDismiss() } }
                    ),
                    canvasInfoSheet: { canvas in canvasInfoSheet(canvas, coordinator: coordinator) }
                )
            }
            .sheet(isPresented: $coordinator.presentationState.isPresentingCanvasImport) {
                CanvasImportDocumentPicker(
                    onPick: { coordinator.importCanvas($0, activeRegionID: coordinator.context.selectedTargetRegionID) },
                    onCancel: coordinator.dismissCanvasImportPicker
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: isShowingCanvasExportDialog) {
                if let exportContext = coordinator.presentationState.export.context {
                    CanvasExportDialogView(
                        availableScopes: exportContext.availableScopes,
                        availableFormats: exportContext.availableFormats(for: coordinator.presentationState.export.scope),
                        hasSelectedDrawing: exportContext.hasSelectedDrawing,
                        hasActiveStroke: exportContext.hasActiveStroke,
                        exportScope: $coordinator.presentationState.export.scope,
                        exportFormat: $coordinator.presentationState.export.format,
                        exportFileName: $coordinator.presentationState.export.fileName,
                        onDismiss: coordinator.dismissCanvasExportDialog,
                        onConfirm: coordinator.confirmCanvasExport
                    )
                }
            }
            .sheet(item: $coordinator.presentationState.export.document) { exportDocument in
                CanvasExportDocumentPicker(
                    sourceURL: exportDocument.fileURL,
                    onComplete: { coordinator.completeCanvasExport(exportDocument) },
                    onCancel: { coordinator.cancelCanvasExport(exportDocument) }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: $coordinator.presentationState.isPresentingCanvasSaveDialog) {
                CanvasSaveDialogView(
                    canvasName: $coordinator.presentationState.canvasSaveName,
                    onDismiss: coordinator.dismissCanvasSaveDialog,
                    onConfirm: coordinator.confirmCanvasSave
                )
                .presentationDetents([.height(220)])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: Binding(
                get: {
                    coordinator.presentationState.infoEditor.isPresenting &&
                        !isSavedCanvasInfoEditor(coordinator.presentationState.infoEditor.target)
                },
                set: { if !$0 { coordinator.requestCanvasInfoDismiss() } }
            )) {
                CanvasInfoEditorView(
                    actionDockSide: actionDockSide,
                    isEditable: coordinator.presentationState.infoEditor.isEditable,
                    requiresNonBlankTitle: coordinator.presentationState.infoEditor.target?.requiresNonBlankTitle == true,
                    stats: coordinator.currentCanvasInfoStats(),
                    title: $coordinator.presentationState.infoEditor.title,
                    notes: $coordinator.presentationState.infoEditor.notes,
                    onCancel: coordinator.cancelCanvasInfoDismiss,
                    onDismiss: coordinator.requestCanvasInfoDismiss
                )
            }
            .sheet(isPresented: isShowingDrawingStatsSheet) {
                DrawingStatsSheetView(
                    sheetState: $coordinator.trackingState.drawingStatsSheetState,
                    actionDockSide: actionDockSide,
                    onCancel: coordinator.cancelDrawingStatsDismiss,
                    onDismiss: coordinator.requestDrawingStatsDismiss
                )
            }
            .confirmationDialog(
                coordinator.presentationState.syncConflict?.prompt.title ?? "",
                isPresented: Binding(
                    get: { coordinator.presentationState.syncConflict != nil },
                    set: { if !$0 { coordinator.presentationState.syncConflict = nil } }
                ),
                titleVisibility: .visible,
                presenting: coordinator.presentationState.syncConflict
            ) { conflict in
                ForEach(Array(conflict.prompt.actions.enumerated()), id: \.offset) { _, action in
                    Button(action.label) {
                        coordinator.resolveCanvasSyncConflict(action.action)
                    }
                }
                Button("Cancel", role: .cancel) {
                    coordinator.presentationState.syncConflict = nil
                }
            } message: { conflict in
                Text(conflict.prompt.message)
            }
    }

    private func isSavedCanvasInfoEditor(_ target: CanvasInfoEditorTarget?) -> Bool {
        if case .savedCanvas? = target {
            return true
        }
        return false
    }

    private func canvasInfoSheet(
        _ savedCanvas: SavedCanvas,
        coordinator: MapScreenCanvasCoordinator
    ) -> AnyView {
        @Bindable var coordinator = coordinator
        return AnyView(
            SavedCanvasInfoSheetView(
                savedCanvas: savedCanvas,
                title: $coordinator.presentationState.infoEditor.title,
                notes: $coordinator.presentationState.infoEditor.notes,
                requiresNonBlankTitle: true,
                stats: coordinator.currentCanvasInfoStats(),
                onCancel: coordinator.cancelCanvasInfoDismiss,
                onDismiss: coordinator.requestCanvasInfoDismiss,
                onApplyChanges: { try await coordinator.applyCurrentSavedCanvasInfo() },
                onEnableSyncRequested: { await coordinator.enableCanvasSync(savedCanvas) },
                onDisableSyncRequested: { await coordinator.disableCanvasSync(savedCanvas) },
                onRetrySyncRequested: { await coordinator.retryCanvasSync(savedCanvas) },
                onResolveSyncRequested: { coordinator.requestCanvasSyncConflictResolution(savedCanvas) },
                onRefreshPublishState: { try await coordinator.refreshCanvasPublishState(savedCanvas) },
                onPublishRequested: { try await coordinator.publishCanvas(savedCanvas, request: $0) },
                onPatchPublishMetadata: { try await coordinator.patchCanvasPublishMetadata(savedCanvas, request: $0) },
                onRebuildPublishedSnapshot: { try await coordinator.rebuildCanvasPublishedSnapshot(savedCanvas) },
                onUnpublishRequested: { try await coordinator.unpublishCanvas(savedCanvas) }
            )
        )
    }

    private var isShowingCanvasExportDialog: Binding<Bool> {
        Binding(
            get: { coordinator.presentationState.export.context != nil },
            set: { if !$0 { coordinator.dismissCanvasExportDialog() } }
        )
    }

    private var isShowingDrawingStatsSheet: Binding<Bool> {
        Binding(
            get: { coordinator.trackingState.drawingStatsSheetState != nil },
            set: { if !$0 { coordinator.requestDrawingStatsDismiss() } }
        )
    }
}

extension View {
    func mapScreenCanvasPresentations(
        coordinator: MapScreenCanvasCoordinator,
        actionDockSide: MapActionDockSide,
        planRows: [LibraryPlanRow],
        onCloudPlanOpenRequested: @escaping (CloudOnlyPlanRow) async -> Void,
        onCloudPlanRestoreRequested: @escaping (CloudOnlyPlanRow) async -> Void
    ) -> some View {
        modifier(
            MapScreenCanvasPresentationsModifier(
                coordinator: coordinator,
                actionDockSide: actionDockSide,
                planRows: planRows,
                onCloudPlanOpenRequested: onCloudPlanOpenRequested,
                onCloudPlanRestoreRequested: onCloudPlanRestoreRequested
            )
        )
    }
}
