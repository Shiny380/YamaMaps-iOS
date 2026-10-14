import Foundation
import SwiftUI

struct SavedCanvasManagementUnavailableError: LocalizedError {
    var errorDescription: String? {
        "Cloud features unavailable right now."
    }
}

struct DestructiveActionDialogCopy: Equatable {
    let title: String
    let message: String
    let confirmLabel: String
}

func buildSavedCanvasDisableSyncDialogCopy(canvas: SavedCanvas) -> DestructiveActionDialogCopy {
    DestructiveActionDialogCopy(
        title: "Disable sync?",
        message: canvas.publish.isPublished
            ? "This deletes private and published cloud copies for this plan, while keeping local copy here."
            : "This removes private cloud copy for this plan and keeps local copy on this device only.",
        confirmLabel: "Disable sync"
    )
}

func buildActivityDisableSyncDialogCopy() -> DestructiveActionDialogCopy {
    DestructiveActionDialogCopy(
        title: "Disable sync?",
        message: "This deletes cloud copy for this activity while keeping local copy on this device.",
        confirmLabel: "Disable sync"
    )
}

func buildSavedCanvasDeleteDialogCopy(canvas: SavedCanvas) -> DestructiveActionDialogCopy {
    if canvas.isSharedPlan {
        return DestructiveActionDialogCopy(
            title: "Delete local copy?",
            message: "This removes the downloaded copy from this device. Your access to the shared plan is unchanged.",
            confirmLabel: "Delete local copy"
        )
    }
    switch (canvas.syncEnabled, canvas.publish.isPublished) {
    case (true, true):
        return DestructiveActionDialogCopy(
            title: "Delete synced plan?",
            message: "This deletes local, private cloud, and published copies for this plan.",
            confirmLabel: "Delete plan"
        )
    case (true, false):
        return DestructiveActionDialogCopy(
            title: "Delete synced plan?",
            message: "This deletes local copy and private cloud copy for this plan.",
            confirmLabel: "Delete plan"
        )
    case (false, true):
        return DestructiveActionDialogCopy(
            title: "Delete local plan?",
            message: "This deletes local copy from this device.",
            confirmLabel: "Delete local copy"
        )
    case (false, false):
        return DestructiveActionDialogCopy(
            title: "Delete local plan?",
            message: "This deletes local copy from this device.",
            confirmLabel: "Delete plan"
        )
    }
}

struct SavedCanvasDeleteConfirmationState: Identifiable {
    let id = UUID()
    let canvas: SavedCanvas

    var copy: DestructiveActionDialogCopy {
        buildSavedCanvasDeleteDialogCopy(canvas: canvas)
    }

    var hasCloudCopy: Bool {
        !canvas.isSharedPlan &&
            canvas.cloud.cloudDocumentID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }
}

private struct SavedCanvasDeleteConfirmationModifier: ViewModifier {
    @Binding var confirmation: SavedCanvasDeleteConfirmationState?
    let onConfirm: (SavedCanvas) -> Void

    func body(content: Content) -> some View {
        content.alert(item: $confirmation) { state in
            Alert(
                title: Text(state.copy.title),
                message: Text(state.copy.message),
                primaryButton: .destructive(Text(state.copy.confirmLabel)) {
                    onConfirm(state.canvas)
                },
                secondaryButton: .cancel()
            )
        }
    }
}

extension View {
    func savedCanvasDeleteConfirmation(
        _ confirmation: Binding<SavedCanvasDeleteConfirmationState?>,
        onConfirm: @escaping (SavedCanvas) -> Void
    ) -> some View {
        modifier(SavedCanvasDeleteConfirmationModifier(confirmation: confirmation, onConfirm: onConfirm))
    }

    @ViewBuilder
    func syncDisableConfirmation(
        copy: DestructiveActionDialogCopy?,
        isPresented: Binding<Bool>,
        onConfirm: @escaping () -> Void
    ) -> some View {
        if let copy {
            alert(copy.title, isPresented: isPresented) {
                Button(copy.confirmLabel, role: .destructive, action: onConfirm)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(copy.message)
            }
        } else {
            self
        }
    }
}

struct LibraryDeleteConfirmationSheet: View {
    let itemLabel: String
    let hasCloudCopy: Bool
    let onDismiss: () -> Void
    let onConfirm: (Bool) async -> Void

    @State private var deleteCloudCopy = false
    @State private var isDeleting = false

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                Text("This removes local copy from this device.")
                if hasCloudCopy {
                    Toggle("Also delete cloud copy", isOn: $deleteCloudCopy)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Delete \(itemLabel)?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onDismiss)
                        .disabled(isDeleting)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .destructive) {
                        Task {
                            isDeleting = true
                            await onConfirm(deleteCloudCopy)
                            isDeleting = false
                            onDismiss()
                        }
                    } label: {
                        if isDeleting {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Text("Delete")
                        }
                    }
                    .disabled(isDeleting)
                }
            }
        }
    }
}

struct SavedCanvasManagementActions {
    let enableSync: (SavedCanvas) async throws -> SavedCanvas
    let disableSync: (SavedCanvas) async throws -> SavedCanvas
    let retrySync: (SavedCanvas) async throws -> SavedCanvas
    let resolveSyncConflict: (SavedCanvas, GeoJSONSyncConflictAction) async throws -> SavedCanvas
    let refreshPublishState: (SavedCanvas) async throws -> SavedCanvas
    let publish: (SavedCanvas, GeoJSONPublishUpsertRequest) async throws -> SavedCanvas
    let patchPublishMetadata: (SavedCanvas, GeoJSONPublishMetadataPatchRequest) async throws -> SavedCanvas
    let rebuildPublishedSnapshot: (SavedCanvas) async throws -> SavedCanvas
    let unpublish: (SavedCanvas) async throws -> SavedCanvas

    static let unavailable = SavedCanvasManagementActions(
        enableSync: { _ in throw SavedCanvasManagementUnavailableError() },
        disableSync: { _ in throw SavedCanvasManagementUnavailableError() },
        retrySync: { _ in throw SavedCanvasManagementUnavailableError() },
        resolveSyncConflict: { _, _ in throw SavedCanvasManagementUnavailableError() },
        refreshPublishState: { _ in throw SavedCanvasManagementUnavailableError() },
        publish: { _, _ in throw SavedCanvasManagementUnavailableError() },
        patchPublishMetadata: { _, _ in throw SavedCanvasManagementUnavailableError() },
        rebuildPublishedSnapshot: { _ in throw SavedCanvasManagementUnavailableError() },
        unpublish: { _ in throw SavedCanvasManagementUnavailableError() }
    )
}

func makeSavedCanvasManagementActions(
    userID: String,
    syncCoordinator: GeoJSONSyncCoordinator?,
    publishController: CanvasPublishController?
) -> SavedCanvasManagementActions {
    SavedCanvasManagementActions(
        enableSync: { canvas in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.enableSync(userID: userID, regionID: canvas.regionID, canvasID: canvas.id) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        disableSync: { canvas in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.disableSync(userID: userID, regionID: canvas.regionID, canvasID: canvas.id) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        retrySync: { canvas in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.retrySync(userID: userID, regionID: canvas.regionID, canvasID: canvas.id) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        resolveSyncConflict: { canvas, action in
            guard let syncCoordinator,
                  let updated = try await syncCoordinator.resolveConflict(userID: userID, regionID: canvas.regionID, canvasID: canvas.id, action: action) else {
                throw SavedCanvasManagementUnavailableError()
            }
            return updated
        },
        refreshPublishState: { canvas in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.refreshPublishState(savedCanvas: canvas)
        },
        publish: { canvas, request in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.publishDocument(savedCanvas: canvas, request: request)
        },
        patchPublishMetadata: { canvas, request in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.patchPublishMetadata(savedCanvas: canvas, request: request)
        },
        rebuildPublishedSnapshot: { canvas in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.rebuildPublishedSnapshot(savedCanvas: canvas)
        },
        unpublish: { canvas in
            guard let publishController else {
                throw SavedCanvasManagementUnavailableError()
            }
            return try await publishController.unpublishDocument(savedCanvas: canvas)
        }
    )
}

func resolveSavedCanvasActionErrorMessage(_ error: Error, fallback: String) -> String {
    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || message == "The operation could not be completed." {
        return fallback
    }
    return message
}
