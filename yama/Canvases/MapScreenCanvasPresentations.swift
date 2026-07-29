import Observation
import SwiftUI

struct MapScreenCanvasPresentationsModifier: ViewModifier {
    let coordinator: MapScreenCanvasCoordinator
    let actionDockSide: MapActionDockSide

    func body(content: Content) -> some View {
        @Bindable var coordinator = coordinator

        content
            .sheet(isPresented: $coordinator.presentationState.isPresentingCanvasPicker) {
                CanvasPickerSheetView(
                    canvases: coordinator.context.savedCanvases,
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
                    onCanvasDeleteRequested: coordinator.deleteSavedCanvas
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
                get: { coordinator.presentationState.infoEditor.isPresenting },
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
        actionDockSide: MapActionDockSide
    ) -> some View {
        modifier(
            MapScreenCanvasPresentationsModifier(
                coordinator: coordinator,
                actionDockSide: actionDockSide
            )
        )
    }
}
