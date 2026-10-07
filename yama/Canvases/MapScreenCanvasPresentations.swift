import Observation
import SwiftUI

@MainActor
struct MapScreenCanvasPresentationsModifier: ViewModifier {
    let coordinator: MapScreenCanvasCoordinator
    let actionDockSide: MapActionDockSide
    let planRows: [LibraryPlanRow]
    let currentUserID: String
    let sharingDataSource: GeoJSONCloudAPI?
    let currentUserHasActivePro: Bool
    let onSharingProFeatureRequired: (GeoJSONSharingProFeature) -> Void
    let onCloudPlanOpenRequested: (CloudOnlyPlanRow) async -> Void
    let onCloudPlanRestoreRequested: (CloudOnlyPlanRow) async -> SavedCanvas?
    let cachedAvatarData: @MainActor @Sendable (String?) -> Data?
    let refreshAvatarData: @MainActor @Sendable (String) async -> Data?

    func body(content: Content) -> some View {
        @Bindable var coordinator = coordinator

        content
            .sheet(isPresented: $coordinator.presentationState.isPresentingCanvasPicker) {
                CanvasPickerSheetView(
                    rows: planRows,
                    currentUserID: currentUserID,
                    currentCanvasID: coordinator.currentCanvasSourceID(),
                    regionName: coordinator.context.activeRegionName,
                    hasWipCanvas: coordinator.hasCurrentDraftCanvas(),
                    onDismiss: coordinator.dismissCanvasPicker,
                    onNewCanvas: coordinator.createNewCanvas,
                    onOpenWipCanvas: coordinator.reopenCurrentDraftCanvas,
                    onImport: coordinator.openCanvasImportPicker,
                    onCanvasSelected: coordinator.openSavedCanvas,
                    onCanvasExportRequested: coordinator.openSavedCanvasExport,
                    onCanvasCopyRequested: { canvas, name, enableSync in
                        coordinator.createSavedCanvasCopy(
                            canvas,
                            name: name,
                            enableSync: enableSync
                        )
                    },
                    onCanvasInfoRequested: { canvas in
                        coordinator.openSavedCanvasInfo(canvas)
                    },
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
                    showsCloudOnlyOptions: coordinator.canvasSaveMode.showsCloudOptions,
                    copyOnly: coordinator.canvasSaveMode.requiresCopy,
                    canCreateCopy: coordinator.canCopyOrExportCurrentCanvas,
                    cloudOnlyPlanSaveChoice: $coordinator.presentationState.cloudOnlyPlanSaveChoice,
                    syncCopyToCloud: $coordinator.presentationState.syncCopyToCloud,
                    onDismiss: coordinator.dismissCanvasSaveDialog,
                    onConfirm: coordinator.confirmCanvasSave
                )
                .presentationDetents([.height(coordinator.canvasSaveMode.showsCloudOptions ? 340 : 220), .large])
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
                    .presentationDetents(
                        coordinator.presentationState.infoEditor.prefersCompactPresentation
                            ? [.medium, .large]
                            : [.large]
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
        let displayedCanvas = {
            coordinator.context.savedCanvases.first { $0.id == savedCanvas.id } ?? savedCanvas
        }
        let sharingContext: GeoJSONDocumentSharingContext? = {
            let canvas = displayedCanvas()
            if let documentID = canvas.cloud.cloudDocumentID,
               !canvas.isLinkOnlyCloudAccess {
                return GeoJSONDocumentSharingContext(
                    documentID: documentID,
                    ownerUserID: canvas.cloud.ownerUserID ?? canvas.userID,
                    permission: canvas.effectiveCloudPermission,
                    currentUserID: currentUserID,
                    restrictions: canvas.cloud.restrictions
                )
            }
            return coordinator.sharingContext(currentUserID: currentUserID)
        }()
        let targetSavedCanvas: SavedCanvas? = {
            let canvas = displayedCanvas()
            return canvas.cloud.cloudDocumentID == nil ? nil : canvas
        }()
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
        let persistedCopyTarget = coordinator.context.savedCanvases.first {
            $0.id == displayedCanvas().id
        }
        let onSaveSharedCopy: (() async -> Void)? = if
            persistedCopyTarget == nil,
            coordinator.cloudOnlyPlanInfoSource()?.summary.isShared(with: currentUserID) == true
        {
            { await coordinator.saveCloudOnlySharedPlanCopy() }
        } else {
            nil
        }
        return AnyView(
            CanvasInfoSheetView(
                canvas: displayedCanvas,
                title: $coordinator.presentationState.infoEditor.title,
                notes: $coordinator.presentationState.infoEditor.notes,
                requiresNonBlankTitle: coordinator.presentationState.infoEditor.target?.requiresNonBlankTitle == true,
                infoHasChanges: coordinator.currentCanvasInfoHasChanges(),
                infoConfirmLabel: coordinator.currentCanvasInfoConfirmLabel(),
                stats: coordinator.currentCanvasInfoStats(),
                isEditable: coordinator.presentationState.infoEditor.isEditable,
                sharingContext: sharingContext,
                sharingDataSource: sharingDataSource,
                currentUserHasActivePro: currentUserHasActivePro,
                onSharingProFeatureRequired: { feature in
                    Task { @MainActor in
                        do {
                            try await coordinator.applyCurrentCanvasInfo()
                        } catch {
                            coordinator.onShowToast("Failed to update plan info")
                            return
                        }
                        coordinator.dismissCanvasInfoEditor()
                        await Task.yield()
                        onSharingProFeatureRequired(feature)
                    }
                },
                onLeftSharedPlan: { await coordinator.handleLeftSharedPlan(targetSavedCanvas) },
                onCreateCopy: persistedCopyTarget.map { source in
                    { name, enableSync in
                        coordinator.createSavedCanvasCopy(
                            source,
                            name: name,
                            enableSync: enableSync
                        )
                    }
                },
                onSaveSharedCopy: onSaveSharedCopy,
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
                    publishUnavailableMessage: displayedCanvas().isLinkOnlyCloudAccess
                        ? "Publishing isn't available for plans shared via link."
                        : coordinator.canvasInfoPublishUnavailableMessage()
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
        currentUserID: String,
        sharingDataSource: GeoJSONCloudAPI?,
        currentUserHasActivePro: Bool,
        onSharingProFeatureRequired: @escaping (GeoJSONSharingProFeature) -> Void,
        onCloudPlanOpenRequested: @escaping (CloudOnlyPlanRow) async -> Void,
        onCloudPlanRestoreRequested: @escaping (CloudOnlyPlanRow) async -> SavedCanvas?,
        cachedAvatarData: @escaping @MainActor @Sendable (String?) -> Data? = { _ in nil },
        refreshAvatarData: @escaping @MainActor @Sendable (String) async -> Data? = { _ in nil }
    ) -> some View {
        modifier(
            MapScreenCanvasPresentationsModifier(
                coordinator: coordinator,
                actionDockSide: actionDockSide,
                planRows: planRows,
                currentUserID: currentUserID,
                sharingDataSource: sharingDataSource,
                currentUserHasActivePro: currentUserHasActivePro,
                onSharingProFeatureRequired: onSharingProFeatureRequired,
                onCloudPlanOpenRequested: onCloudPlanOpenRequested,
                onCloudPlanRestoreRequested: onCloudPlanRestoreRequested,
                cachedAvatarData: cachedAvatarData,
                refreshAvatarData: refreshAvatarData
            )
        )
    }
}
