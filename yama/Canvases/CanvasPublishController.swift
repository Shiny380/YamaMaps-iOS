import Foundation

enum CanvasPublishControllerError: Error, Equatable, LocalizedError {
    case canvasUnavailable
    case missingPrivateSyncLinkage
    case insufficientPermission

    var errorDescription: String? {
        switch self {
        case .canvasUnavailable:
            "This plan is no longer available locally."
        case .missingPrivateSyncLinkage:
            "Enable private sync before managing publish state."
        case .insufficientPermission:
            "You don't have permission to manage publishing for this plan."
        }
    }
}

protocol GeoJSONPublishCloudDataSource {
    func getPublishMetadata(documentID: String) async throws -> GeoJSONPublishMetadata
    func publishOrRebuildDocument(
        documentID: String,
        requestBody: GeoJSONPublishUpsertRequest?,
        expectedVersion: Int?
    ) async throws -> GeoJSONPublishUpsertResponse
    func patchPublishMetadata(documentID: String, requestBody: GeoJSONPublishMetadataPatchRequest) async throws
    func unpublishDocument(documentID: String) async throws
}

extension GeoJSONCloudAPI: GeoJSONPublishCloudDataSource {}

@MainActor
final class CanvasPublishController {
    private let canvasStore: any SavedCanvasStoring
    private let publishDataSource: any GeoJSONPublishCloudDataSource

    init(
        canvasStore: any SavedCanvasStoring,
        publishDataSource: any GeoJSONPublishCloudDataSource
    ) {
        self.canvasStore = canvasStore
        self.publishDataSource = publishDataSource
    }

    func refreshPublishState(savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let latest = try requireLatestCanvas(savedCanvas)
        guard let documentID = latest.publishDocumentIDForManagement else {
            return try clearPublishState(latest)
        }

        do {
            let metadata = try await publishDataSource.getPublishMetadata(documentID: documentID)
            return try persistPublishState(latest, publishState: metadata.savedCanvasPublishState)
        } catch let error as GeoJSONHTTPError {
            guard error.isNotFound else {
                throw error
            }
            return try clearPublishState(latest)
        }
    }

    func publishDocument(
        savedCanvas: SavedCanvas,
        request: GeoJSONPublishUpsertRequest
    ) async throws -> SavedCanvas {
        let latest = try requireLatestCanvas(savedCanvas)
        let documentID = try requirePublishDocumentID(latest)
        try requirePublishPermission(latest)
        let response = try await publishDataSource.publishOrRebuildDocument(
            documentID: documentID,
            requestBody: request,
            expectedVersion: latest.cloud.cloudVersion
        )
        let partiallyUpdated = try persistPublishState(
            latest,
            publishState: latest.publish.mergingPublishUpsertResponse(response)
        )
        return try await refreshPublishStateAfterPublish(partiallyUpdated)
    }

    func rebuildPublishedSnapshot(savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let latest = try requireLatestCanvas(savedCanvas)
        let documentID = try requirePublishDocumentID(latest)
        try requirePublishPermission(latest)
        let response = try await publishDataSource.publishOrRebuildDocument(
            documentID: documentID,
            requestBody: nil,
            expectedVersion: latest.cloud.cloudVersion
        )
        let partiallyUpdated = try persistPublishState(
            latest,
            publishState: latest.publish.mergingPublishUpsertResponse(response)
        )
        return try await refreshPublishStateAfterPublish(partiallyUpdated)
    }

    func patchPublishMetadata(
        savedCanvas: SavedCanvas,
        request: GeoJSONPublishMetadataPatchRequest
    ) async throws -> SavedCanvas {
        let latest = try requireLatestCanvas(savedCanvas)
        let documentID = try requirePublishDocumentID(latest)
        try requirePublishPermission(latest)
        try await publishDataSource.patchPublishMetadata(documentID: documentID, requestBody: request)
        return try await refreshPublishState(savedCanvas: latest)
    }

    func unpublishDocument(savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        let latest = try requireLatestCanvas(savedCanvas)
        let documentID = try requirePublishDocumentID(latest)
        try requirePublishPermission(latest)
        try await publishDataSource.unpublishDocument(documentID: documentID)
        return try clearPublishState(latest)
    }

    private func requireLatestCanvas(_ savedCanvas: SavedCanvas) throws -> SavedCanvas {
        guard let latest = try canvasStore.loadCanvas(
            userID: savedCanvas.userID,
            regionID: savedCanvas.regionID,
            canvasID: savedCanvas.id
        ) else {
            throw CanvasPublishControllerError.canvasUnavailable
        }
        return latest
    }

    private func requirePublishDocumentID(_ savedCanvas: SavedCanvas) throws -> String {
        guard let documentID = savedCanvas.publishDocumentIDForManagement else {
            throw CanvasPublishControllerError.missingPrivateSyncLinkage
        }
        return documentID
    }

    private func requirePublishPermission(_ savedCanvas: SavedCanvas) throws {
        guard savedCanvas.canManageCloudPublication else {
            throw CanvasPublishControllerError.insufficientPermission
        }
    }

    private func persistPublishState(
        _ savedCanvas: SavedCanvas,
        publishState: SavedCanvasPublishState
    ) throws -> SavedCanvas {
        try canvasStore.saveCanvas(savedCanvas.copying(publish: publishState), previousCanvasID: nil)
    }

    private func clearPublishState(_ savedCanvas: SavedCanvas) throws -> SavedCanvas {
        try persistPublishState(savedCanvas, publishState: SavedCanvasPublishState())
    }

    private func refreshPublishStateAfterPublish(_ savedCanvas: SavedCanvas) async throws -> SavedCanvas {
        do {
            return try await refreshPublishState(savedCanvas: savedCanvas)
        } catch {
            return savedCanvas
        }
    }
}

private extension SavedCanvas {
    var publishDocumentIDForManagement: String? {
        cloud.cloudDocumentID?.trimmedNonEmpty
    }

    func copying(publish: SavedCanvasPublishState) -> SavedCanvas {
        SavedCanvas(
            id: id,
            userID: userID,
            regionID: regionID,
            info: info,
            createdAtEpochMilliseconds: createdAtEpochMilliseconds,
            updatedAtEpochMilliseconds: updatedAtEpochMilliseconds,
            drawings: drawings,
            cloud: cloud,
            publish: publish
        )
    }
}

private extension SavedCanvasPublishState {
    func mergingPublishUpsertResponse(_ response: GeoJSONPublishUpsertResponse) -> SavedCanvasPublishState {
        SavedCanvasPublishState(
            publishedDocumentID: response.publishedDocumentID,
            publishedSlug: response.slug,
            publishedTitle: publishedTitle,
            publishedDescription: publishedDescription,
            publishedVisibility: response.visibility,
            publishedModerationStatus: publishedModerationStatus,
            publishedSourceVersion: response.sourceVersion,
            publishedSizeBytes: publishedSizeBytes,
            publishedBoundingBox: publishedBoundingBox,
            publishedCentroid: publishedCentroid,
            publishedReportCount: publishedReportCount,
            publishedCreatedAt: publishedCreatedAt,
            publishedUpdatedAt: publishedUpdatedAt
        )
    }
}

private extension GeoJSONPublishMetadata {
    var savedCanvasPublishState: SavedCanvasPublishState {
        SavedCanvasPublishState(
            publishedDocumentID: id,
            publishedSlug: slug,
            publishedTitle: title,
            publishedDescription: description,
            publishedVisibility: visibility,
            publishedModerationStatus: moderationStatus,
            publishedSourceVersion: sourceVersion,
            publishedSizeBytes: sizeBytes,
            publishedBoundingBox: bbox,
            publishedCentroid: centroid,
            publishedReportCount: reportCount,
            publishedCreatedAt: createdAt,
            publishedUpdatedAt: updatedAt
        )
    }
}

private extension GeoJSONHTTPError {
    var isNotFound: Bool {
        if case .notFound = self {
            return true
        }
        return false
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
