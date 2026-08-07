import Foundation
import SwiftUI

struct SavedCanvasManagementUnavailableError: LocalizedError {
    var errorDescription: String? {
        "Cloud features unavailable right now."
    }
}

struct SavedCanvasActionDialogCopy: Equatable {
    let title: String
    let message: String
    let confirmLabel: String
}

func buildSavedCanvasDisableSyncDialogCopy(canvas: SavedCanvas) -> SavedCanvasActionDialogCopy {
    SavedCanvasActionDialogCopy(
        title: "Disable sync?",
        message: canvas.publish.isPublished
            ? "This deletes private and published cloud copies for this plan, while keeping local copy here."
            : "This removes private cloud copy for this plan and keeps local copy on this device only.",
        confirmLabel: "Disable sync"
    )
}

func buildSavedCanvasDeleteDialogCopy(canvas: SavedCanvas) -> SavedCanvasActionDialogCopy {
    switch (canvas.syncEnabled, canvas.publish.isPublished) {
    case (true, true):
        return SavedCanvasActionDialogCopy(
            title: "Delete synced plan?",
            message: "This deletes local, private cloud, and published copies for this plan.",
            confirmLabel: "Delete plan"
        )
    case (true, false):
        return SavedCanvasActionDialogCopy(
            title: "Delete synced plan?",
            message: "This deletes local copy and private cloud copy for this plan.",
            confirmLabel: "Delete plan"
        )
    case (false, true):
        return SavedCanvasActionDialogCopy(
            title: "Delete local plan?",
            message: "This deletes local copy from this device.",
            confirmLabel: "Delete local copy"
        )
    case (false, false):
        return SavedCanvasActionDialogCopy(
            title: "Delete local plan?",
            message: "This deletes local copy from this device.",
            confirmLabel: "Delete plan"
        )
    }
}

struct SavedCanvasDeleteConfirmationState: Identifiable {
    let id = UUID()
    let canvas: SavedCanvas

    var copy: SavedCanvasActionDialogCopy {
        buildSavedCanvasDeleteDialogCopy(canvas: canvas)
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
