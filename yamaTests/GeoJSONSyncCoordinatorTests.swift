import Foundation
import Testing
@testable import yama

@MainActor
struct GeoJSONSyncCoordinatorTests {

    @Test func retrySyncFirstCreateReplacesLocalIDAndSessionReferences() async throws {
        let store = InMemorySavedCanvasStore()
        let session = DrawingCanvasSessionState()
        session.currentCanvasSourceID = "local-1"
        session.setDraft(CanvasDraft(sourceCanvasID: "local-1"), forRegionID: "region-1")
        try store.saveCanvas(sampleCanvas(
            id: "local-1",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            createResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "server-1",
                version: 0,
                created: true
            )
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            sourceIDReplacer: { oldCanvasID, newCanvasID in
                await MainActor.run {
                    session.replaceCanvasSourceID(oldCanvasID: oldCanvasID, newCanvasID: newCanvasID)
                }
            },
            nowProvider: { 1_000 }
        )

        let updated = try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: "local-1")

        #expect(updated?.id == "server-1")
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "local-1") == nil)
        let saved = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "server-1"))
        #expect(saved.cloud.cloudDocumentID == "server-1")
        #expect(saved.cloud.cloudVersion == 0)
        #expect(!saved.cloud.cloudSyncDirty)
        #expect(saved.cloud.syncStatus == .clean)
        #expect(session.currentCanvasSourceID == "server-1")
        #expect(session.draft(forRegionID: "region-1")?.sourceCanvasID == "server-1")
        #expect(try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: "local-1") == nil)
        #expect(try await coordinator.disableSync(userID: "user-1", regionID: "region-1", canvasID: "local-1") == nil)
    }

    @Test func reconcileDownloadsRemoteDocsAndKeepsMissingDocsLocalOnly() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "doc-missing",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-missing",
                cloudVersion: 3,
                syncStatus: .clean
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [
                GeoJSONPrivateDocumentListItem(
                    documentID: "doc-remote",
                    name: "Remote ridge",
                    version: 4,
                    sizeBytes: 4_096,
                    publishedSlug: "remote-ridge-a1"
                )
            ]),
            downloads: [
                "doc-remote": sampleGeoJSON(regionID: "region-9", canvasName: "Remote ridge", featureID: "poi-9")
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api, nowProvider: { 2_000 })

        let result = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        #expect(result.downloadedDocumentCount == 1)
        #expect(result.remoteMissingCount == 1)
        let missing = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-missing"))
        #expect(missing.cloud.deleteState == .remoteMissing)
        #expect(missing.cloud.syncStatus == .localOnly)
        #expect(!missing.cloud.syncEnabled)
        let downloaded = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-9", canvasID: "doc-remote"))
        #expect(downloaded.cloud.syncStatus == .clean)
        #expect(downloaded.cloud.cloudVersion == 4)
        #expect(downloaded.cloud.cloudSizeBytes == 4_096)
        #expect(downloaded.publish.publishedSlug == "remote-ridge-a1")
        #expect(downloaded.publish.isPublished)
    }

    @Test func reconcileSyncsPublishedSlugFromRemoteList() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "doc-published",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-published",
                cloudVersion: 3,
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(
                publishedDocumentID: "pub-1",
                publishedSlug: "old-slug",
                publishedTitle: "Published ridge"
            )
        ))
        try store.saveCanvas(sampleCanvas(
            id: "doc-unpublished",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-unpublished",
                cloudVersion: 2,
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(
                publishedDocumentID: "pub-2",
                publishedSlug: "stale-slug"
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [
                GeoJSONPrivateDocumentListItem(
                    documentID: "doc-published",
                    name: "Published ridge",
                    version: 3,
                    sizeBytes: 2_048,
                    publishedSlug: "fresh-slug"
                ),
                GeoJSONPrivateDocumentListItem(
                    documentID: "doc-unpublished",
                    name: "Unpublished ridge",
                    version: 2,
                    sizeBytes: 1_024,
                    publishedSlug: nil
                )
            ])
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        let published = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-published"))
        #expect(published.publish.publishedSlug == "fresh-slug")
        #expect(published.publish.publishedDocumentID == "pub-1")
        #expect(published.publish.isPublished)

        let unpublished = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-unpublished"))
        #expect(unpublished.publish.publishedSlug == nil)
        #expect(unpublished.publish.publishedDocumentID == nil)
        #expect(!unpublished.publish.isPublished)
    }

    @Test func reconcileMarksOutOfDateAndConflictStates() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "doc-clean",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-clean",
                cloudVersion: 1,
                cloudSyncDirty: false,
                syncStatus: .clean
            )
        ))
        try store.saveCanvas(sampleCanvas(
            id: "doc-dirty",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-dirty",
                cloudVersion: 1,
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [
                GeoJSONPrivateDocumentListItem(documentID: "doc-clean", name: "Clean", version: 2, sizeBytes: 2_048, publishedSlug: nil),
                GeoJSONPrivateDocumentListItem(documentID: "doc-dirty", name: "Dirty", version: 2, sizeBytes: 3_072, publishedSlug: nil)
            ])
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        let result = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        #expect(result.outOfDateCount == 1)
        #expect(result.conflictCount == 1)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-clean")?.cloud.syncStatus == .outOfDate)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-clean")?.cloud.cloudVersion == 1)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-clean")?.cloud.cloudSizeBytes == 2_048)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-dirty")?.cloud.syncStatus == .conflict)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-dirty")?.cloud.cloudVersion == 1)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-dirty")?.cloud.cloudSizeBytes == 3_072)
    }

    @Test func disableSyncForPublishedDocKeepsRestorableDocumentID() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "doc-7",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-7",
                cloudVersion: 5,
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(
                publishedDocumentID: "pub-7",
                publishedSlug: "doc-7"
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource()
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api, nowProvider: { 9_000 })

        let updated = try await coordinator.disableSync(userID: "user-1", regionID: "region-1", canvasID: "doc-7")

        #expect(api.deletedDocumentIDs == ["doc-7"])
        #expect(updated?.cloud.deleteState == .softDeletedPublished)
        #expect(updated?.cloud.restorableCloudDocumentID == "doc-7")
        #expect(updated?.cloud.deletedAtEpochMilliseconds == 9_000)
        #expect(!(updated?.cloud.syncEnabled ?? true))
        #expect(updated?.publish.isPublished == true)
    }

    @Test func retrySyncRestoredCanvasUsesUpdatePath() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "local-restore",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: nil,
                cloudVersion: nil,
                cloudSyncDirty: true,
                syncStatus: .dirty,
                deleteState: .softDeletedPublished,
                restorableCloudDocumentID: "doc-restore"
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            updateResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "doc-restore",
                version: 9,
                created: false
            )
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api, nowProvider: { 7_000 })

        let updated = try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: "local-restore")

        #expect(updated?.id == "doc-restore")
        #expect(api.createCallCount == 0)
        #expect(api.updatedDocumentIDs == ["doc-restore"])
        let saved = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-restore"))
        #expect(saved.cloud.cloudDocumentID == "doc-restore")
        #expect(saved.cloud.cloudVersion == 9)
        #expect(saved.cloud.deleteState == .none)
        #expect(saved.cloud.restorableCloudDocumentID == nil)
    }

    @Test func resolveConflictCopyAndSyncDuplicatesLocalCopyThenOverwritesLocal() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "doc-1",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-1",
                cloudVersion: 1,
                cloudSyncDirty: true,
                syncStatus: .conflict
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [
                GeoJSONPrivateDocumentListItem(documentID: "doc-1", name: "Remote", version: 2, sizeBytes: 100, publishedSlug: nil)
            ]),
            downloads: [
                "doc-1": sampleGeoJSON(regionID: "region-1", canvasName: "Remote", featureID: "remote-feature")
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            nowProvider: { 3_000 },
            uuidProvider: { "copy-1" }
        )

        let updated = try await coordinator.resolveConflict(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "doc-1",
            action: .copyAndSync
        )

        let copied = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "copy-1"))
        #expect(copied.cloud == SavedCanvasCloudState())
        #expect(copied.publish == SavedCanvasPublishState())
        #expect(updated?.id == "doc-1")
        #expect(updated?.name == "Remote")
        let all = try store.loadAllCanvases(userID: "user-1")
        #expect(all.count == 2)
    }

    @Test func failedUploadPersistsErrorState() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "local-error",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            createError: GeoJSONHTTPError.documentTooLarge(statusCode: 413, responseBody: Data())
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api, nowProvider: { 8_000 })

        await #expect(throws: GeoJSONHTTPError.documentTooLarge(statusCode: 413, responseBody: Data())) {
            _ = try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: "local-error")
        }

        let saved = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "local-error"))
        #expect(saved.cloud.syncStatus == .error)
        #expect(saved.cloud.syncErrorCode == .tooLarge)
        #expect(saved.cloud.cloudSyncDirty)
        #expect(saved.cloud.lastSyncAttemptAtEpochMilliseconds == 8_000)
    }

    private func sampleCanvas(
        id: String,
        cloud: SavedCanvasCloudState,
        publish: SavedCanvasPublishState? = nil
    ) -> SavedCanvas {
        SavedCanvas(
            id: id,
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: id, notes: "notes"),
            createdAtEpochMilliseconds: 10,
            updatedAtEpochMilliseconds: 20,
            drawings: [],
            cloud: cloud,
            publish: publish ?? SavedCanvasPublishState()
        )
    }

    private func sampleGeoJSON(regionID: String, canvasName: String, featureID: String) -> String {
        """
        {
          "type": "FeatureCollection",
          "metadata": {
            "regionId": "\(regionID)",
            "canvasName": "\(canvasName)"
          },
          "features": [
            {
              "type": "Feature",
              "id": "\(featureID)",
              "geometry": {
                "type": "Point",
                "coordinates": [139.7, 35.6]
              },
              "properties": {
                "mode": "POI",
                "colorHex": "#FF0000"
              }
            }
          ]
        }
        """
    }
}

private final class InMemorySavedCanvasStore: SavedCanvasStoring {
    private var canvases: [String: SavedCanvas] = [:]

    func loadAllCanvases(userID: String) throws -> [SavedCanvas] {
        canvases.values
            .filter { $0.userID == userID }
            .sorted { $0.updatedAtEpochMilliseconds > $1.updatedAtEpochMilliseconds }
    }

    func loadCanvas(userID: String, regionID: String, canvasID: String) throws -> SavedCanvas? {
        canvases[canvasID]
            .flatMap { $0.userID == userID && $0.regionID == regionID ? $0 : nil }
    }

    @discardableResult
    func saveCanvas(_ canvas: SavedCanvas, previousCanvasID: String? = nil) throws -> SavedCanvas {
        if let previousCanvasID {
            canvases.removeValue(forKey: previousCanvasID)
        }
        canvases[canvas.id] = canvas
        return canvas
    }
}

private final class FakeGeoJSONPrivateCloudDataSource: GeoJSONPrivateCloudDataSource {
    var listResponse: GeoJSONPrivateDocumentListResponse
    var createResponse: GeoJSONPrivateDocumentUpsertResponse
    var updateResponse: GeoJSONPrivateDocumentUpsertResponse
    var downloads: [String: String]
    var createError: Error?
    var updateError: Error?
    var deleteError: Error?

    private(set) var createCallCount = 0
    private(set) var updatedDocumentIDs: [String] = []
    private(set) var deletedDocumentIDs: [String] = []

    init(
        listResponse: GeoJSONPrivateDocumentListResponse = GeoJSONPrivateDocumentListResponse(documents: []),
        createResponse: GeoJSONPrivateDocumentUpsertResponse = GeoJSONPrivateDocumentUpsertResponse(documentID: "created-doc", version: 0, created: true),
        updateResponse: GeoJSONPrivateDocumentUpsertResponse = GeoJSONPrivateDocumentUpsertResponse(documentID: "updated-doc", version: 9, created: false),
        downloads: [String: String] = [:],
        createError: Error? = nil,
        updateError: Error? = nil,
        deleteError: Error? = nil
    ) {
        self.listResponse = listResponse
        self.createResponse = createResponse
        self.updateResponse = updateResponse
        self.downloads = downloads
        self.createError = createError
        self.updateError = updateError
        self.deleteError = deleteError
    }

    func listPrivateDocuments() async throws -> GeoJSONPrivateDocumentListResponse {
        listResponse
    }

    func downloadPrivateDocumentGeoJSON(documentID: String) async throws -> String {
        guard let payload = downloads[documentID] else {
            throw StubFailure(message: "Missing download for \(documentID)")
        }
        return payload
    }

    func createPrivateDocument(geoJSON: String) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        createCallCount += 1
        if let createError {
            throw createError
        }
        return createResponse
    }

    func updateOrRestorePrivateDocument(documentID: String, geoJSON: String) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        updatedDocumentIDs.append(documentID)
        if let updateError {
            throw updateError
        }
        return updateResponse
    }

    func deletePrivateDocument(documentID: String) async throws {
        if let deleteError {
            throw deleteError
        }
        deletedDocumentIDs.append(documentID)
    }
}
