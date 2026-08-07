import Foundation

struct SavedCanvasManagementUnavailableError: LocalizedError {
    var errorDescription: String? {
        "Cloud features unavailable right now."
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

func resolveSavedCanvasActionErrorMessage(_ error: Error, fallback: String) -> String {
    let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    if message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || message == "The operation could not be completed." {
        return fallback
    }
    return message
}
