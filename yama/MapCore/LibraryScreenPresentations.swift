import SwiftUI

private struct LibraryScreenPresentationsModifier: ViewModifier {
    @Binding var isPresentingImportPicker: Bool
    @Binding var canvasExportContext: CanvasExportContext?
    @Binding var canvasExportFileName: String
    @Binding var canvasExportDocument: ExportedCanvasDocument?
    @Binding var recordingExportDocument: ExportedRecordingDocument?

    let onImportDocument: (URL) -> Void
    let onCanvasExportConfirm: () -> Void
    let onCanvasExportComplete: (ExportedCanvasDocument) -> Void
    let onCanvasExportCancel: (ExportedCanvasDocument) -> Void
    let onRecordingExportComplete: (ExportedRecordingDocument) -> Void
    let onRecordingExportCancel: (ExportedRecordingDocument) -> Void

    private var isShowingCanvasExportDialog: Binding<Bool> {
        Binding(
            get: { canvasExportContext != nil },
            set: { if !$0 { canvasExportContext = nil } }
        )
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresentingImportPicker) {
                LibraryImportDocumentPicker(
                    onPick: { sourceURL in
                        isPresentingImportPicker = false
                        onImportDocument(sourceURL)
                    },
                    onCancel: { isPresentingImportPicker = false }
                )
                .ignoresSafeArea()
            }
            .sheet(isPresented: isShowingCanvasExportDialog) {
                if let canvasExportContext {
                    CanvasExportDialogView(
                        availableScopes: canvasExportContext.availableScopes,
                        availableFormats: canvasExportContext.availableFormats(for: .entireCanvas),
                        hasSelectedDrawing: canvasExportContext.hasSelectedDrawing,
                        hasActiveStroke: canvasExportContext.hasActiveStroke,
                        exportScope: .constant(.entireCanvas),
                        exportFormat: .constant(.geoJSON),
                        exportFileName: $canvasExportFileName,
                        onDismiss: { self.canvasExportContext = nil },
                        onConfirm: onCanvasExportConfirm
                    )
                }
            }
            .sheet(item: $canvasExportDocument) { exportDocument in
                CanvasExportDocumentPicker(
                    sourceURL: exportDocument.fileURL,
                    onComplete: { onCanvasExportComplete(exportDocument) },
                    onCancel: { onCanvasExportCancel(exportDocument) }
                )
                .ignoresSafeArea()
            }
            .sheet(item: $recordingExportDocument) { exportDocument in
                RecordingExportDocumentPicker(
                    sourceURL: exportDocument.fileURL,
                    onComplete: { onRecordingExportComplete(exportDocument) },
                    onCancel: { onRecordingExportCancel(exportDocument) }
                )
                .ignoresSafeArea()
            }
    }
}

extension View {
    func libraryScreenPresentations(
        isPresentingImportPicker: Binding<Bool>,
        canvasExportContext: Binding<CanvasExportContext?>,
        canvasExportFileName: Binding<String>,
        canvasExportDocument: Binding<ExportedCanvasDocument?>,
        recordingExportDocument: Binding<ExportedRecordingDocument?>,
        onImportDocument: @escaping (URL) -> Void,
        onCanvasExportConfirm: @escaping () -> Void,
        onCanvasExportComplete: @escaping (ExportedCanvasDocument) -> Void,
        onCanvasExportCancel: @escaping (ExportedCanvasDocument) -> Void,
        onRecordingExportComplete: @escaping (ExportedRecordingDocument) -> Void,
        onRecordingExportCancel: @escaping (ExportedRecordingDocument) -> Void
    ) -> some View {
        modifier(
            LibraryScreenPresentationsModifier(
                isPresentingImportPicker: isPresentingImportPicker,
                canvasExportContext: canvasExportContext,
                canvasExportFileName: canvasExportFileName,
                canvasExportDocument: canvasExportDocument,
                recordingExportDocument: recordingExportDocument,
                onImportDocument: onImportDocument,
                onCanvasExportConfirm: onCanvasExportConfirm,
                onCanvasExportComplete: onCanvasExportComplete,
                onCanvasExportCancel: onCanvasExportCancel,
                onRecordingExportComplete: onRecordingExportComplete,
                onRecordingExportCancel: onRecordingExportCancel
            )
        )
    }
}
