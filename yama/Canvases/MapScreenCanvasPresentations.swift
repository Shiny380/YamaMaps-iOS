import Observation
import SwiftUI

struct MapScreenCanvasPresentationsModifier: ViewModifier {
    let coordinator: MapScreenCanvasCoordinator
    let actionDockSide: MapActionDockSide
    let planRows: [LibraryPlanRow]
    let onCloudPlanOpenRequested: (CloudOnlyPlanRow) async -> Void
    let onCloudPlanRestoreRequested: (CloudOnlyPlanRow) async -> SavedCanvas?
    let cachedAvatarData: @MainActor (String?) -> Data?
    let refreshAvatarData: @MainActor (String) async -> Data?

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
                    onCloudPlanRestoreRequested: { row in
                        _ = await onCloudPlanRestoreRequested(row)
                    },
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
                    showsCloudOnlyOptions: coordinator.isSavingCloudOnlyPlan,
                    cloudOnlyPlanSaveChoice: $coordinator.presentationState.cloudOnlyPlanSaveChoice,
                    syncCopyToCloud: $coordinator.presentationState.syncCopyToCloud,
                    onDismiss: coordinator.dismissCanvasSaveDialog,
                    onConfirm: coordinator.confirmCanvasSave
                )
                .presentationDetents([.height(coordinator.isSavingCloudOnlyPlan ? 340 : 220), .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: Binding(
                get: {
                    coordinator.presentationState.infoEditor.isPresenting &&
                        !coordinator.presentationState.isPresentingCanvasPicker
                },
                set: { if !$0 { coordinator.requestCanvasInfoDismiss() } }
            )) {
                canvasInfoSheet(coordinator.currentCanvasInfoSheetCanvas(), coordinator: coordinator)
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
        let cloudUnavailableMessage = coordinator.canvasInfoCloudUnavailableMessage()
        let cloudNotice: CanvasInfoSheetCloudNotice?
        if let source = coordinator.cloudOnlyPlanInfoSource(), let cloudUnavailableMessage {
            cloudNotice = CanvasInfoSheetCloudNotice(
                message: cloudUnavailableMessage,
                actionTitle: "Restore plan",
                action: {
                    guard let restoredCanvas = await onCloudPlanRestoreRequested(
                        CloudOnlyPlanRow(
                            summary: source.summary,
                            inferredRegionID: coordinator.context.selectedTargetRegionID,
                            regionDisplayLabel: coordinator.context.activeRegionName ?? "Cloud"
                        )
                    ) else {
                        return
                    }
                    coordinator.replaceCurrentCloudOnlyPlan(with: restoredCanvas)
                }
            )
        } else if let cloudUnavailableMessage {
            cloudNotice = CanvasInfoSheetCloudNotice(
                message: cloudUnavailableMessage,
                actionTitle: "Save plan",
                action: { await coordinator.openCanvasSaveFromInfo() }
            )
        } else {
            cloudNotice = nil
        }
        return AnyView(
            CanvasInfoSheetView(
                canvas: {
                    coordinator.context.savedCanvases.first { $0.id == savedCanvas.id } ?? savedCanvas
                },
                title: $coordinator.presentationState.infoEditor.title,
                notes: $coordinator.presentationState.infoEditor.notes,
                requiresNonBlankTitle: coordinator.presentationState.infoEditor.target?.requiresNonBlankTitle == true,
                stats: coordinator.currentCanvasInfoStats(),
                onCancel: coordinator.cancelCanvasInfoDismiss,
                onDismiss: coordinator.requestCanvasInfoDismiss,
                onApplyChanges: { try await coordinator.applyCurrentCanvasInfo() },
                onEnableSyncRequested: { await coordinator.enableCanvasSync($0) },
                onDisableSyncRequested: { await coordinator.disableCanvasSync($0) },
                onRetrySyncRequested: { await coordinator.retryCanvasSync($0) },
                onResolveSyncRequested: coordinator.requestCanvasSyncConflictResolution,
                onRefreshPublishState: coordinator.refreshCanvasPublishState,
                onPublishRequested: { try await coordinator.publishCanvas($0, request: $1) },
                onPatchPublishMetadata: { try await coordinator.patchCanvasPublishMetadata($0, request: $1) },
                onRebuildPublishedSnapshot: coordinator.rebuildCanvasPublishedSnapshot,
                onUnpublishRequested: coordinator.unpublishCanvas,
                availability: CanvasInfoSheetAvailability(
                    cloudNotice: cloudNotice,
                    publishUnavailableMessage: coordinator.canvasInfoPublishUnavailableMessage()
                ),
                showsPublishedAuthor: coordinator.isCurrentCommunityPublishedPlan(),
                publishedAuthor: coordinator.currentCommunityPublishedAuthor(),
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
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
        onCloudPlanRestoreRequested: @escaping (CloudOnlyPlanRow) async -> SavedCanvas?,
        cachedAvatarData: @escaping @MainActor (String?) -> Data? = { _ in nil },
        refreshAvatarData: @escaping @MainActor (String) async -> Data? = { _ in nil }
    ) -> some View {
        modifier(
            MapScreenCanvasPresentationsModifier(
                coordinator: coordinator,
                actionDockSide: actionDockSide,
                planRows: planRows,
                onCloudPlanOpenRequested: onCloudPlanOpenRequested,
                onCloudPlanRestoreRequested: onCloudPlanRestoreRequested,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
        )
    }
}
