import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum CanvasDocumentType {
    static let geoJSON: UTType = UTType(filenameExtension: "geojson") ?? .json
    static let gpx: UTType = UTType(filenameExtension: "gpx") ?? .xml
}

struct CanvasImportDocumentPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [CanvasDocumentType.geoJSON], asCopy: true)
        controller.delegate = context.coordinator
        controller.allowsMultipleSelection = false
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        let onCancel: () -> Void

        init(onPick: @escaping (URL) -> Void, onCancel: @escaping () -> Void) {
            self.onPick = onPick
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else {
                onCancel()
                return
            }
            onPick(url)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

struct CanvasExportDocumentPicker: UIViewControllerRepresentable {
    let sourceURL: URL
    let onComplete: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onComplete: onComplete, onCancel: onCancel)
    }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forExporting: [sourceURL], asCopy: true)
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onComplete: () -> Void
        let onCancel: () -> Void

        init(onComplete: @escaping () -> Void, onCancel: @escaping () -> Void) {
            self.onComplete = onComplete
            self.onCancel = onCancel
        }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            onComplete()
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            onCancel()
        }
    }
}

struct CanvasExportDialogView: View {
    let availableScopes: [ExportScope]
    let availableFormats: [DrawingExportFormat]
    let hasSelectedDrawing: Bool
    let hasActiveStroke: Bool
    @Binding var exportScope: ExportScope
    @Binding var exportFormat: DrawingExportFormat
    @Binding var exportFileName: String
    let onDismiss: () -> Void
    let onConfirm: () -> Void

    private var canConfirm: Bool {
        !exportFileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            availableScopes.contains(exportScope) &&
            availableFormats.contains(exportFormat) &&
            !hasActiveStroke &&
            (exportScope != .selectedDrawing || hasSelectedDrawing)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Export") {
                    Text("Choose what to export and confirm the file name before picking a destination.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Scope") {
                    ForEach(availableScopes, id: \.rawValue) { scope in
                        Button {
                            exportScope = scope
                        } label: {
                            optionRow(label: scope.label, selected: exportScope == scope)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if availableFormats.count > 1 {
                    Section("Format") {
                        ForEach(availableFormats, id: \.rawValue) { format in
                            Button {
                                exportFormat = format
                            } label: {
                                optionRow(label: format.label, selected: exportFormat == format)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Section("File name") {
                    TextField("File name", text: $exportFileName)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                if exportScope == .selectedDrawing && !hasSelectedDrawing {
                    Section {
                        Text("Select a drawing first, or switch to Entire canvas.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                if hasActiveStroke {
                    Section {
                        Text("Finish or cancel the active stroke before exporting committed drawings.")
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Export drawing")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: onConfirm)
                        .disabled(!canConfirm)
                }
            }
        }
    }

    @ViewBuilder
    private func optionRow(label: String, selected: Bool) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 0)
            if selected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
            }
        }
    }
}
