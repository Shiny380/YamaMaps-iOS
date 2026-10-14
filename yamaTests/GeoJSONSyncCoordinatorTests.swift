import Foundation
import Testing
@testable import yama

@MainActor
struct GeoJSONSyncCoordinatorTests {

    @Test func retrySyncFirstCreateKeepsLocalID() async throws {
        let store = InMemorySavedCanvasStore()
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
            nowProvider: { 1_000 }
        )

        let updated = try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: "local-1")

        #expect(updated?.id == "local-1")
        let saved = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "local-1"))
        #expect(saved.cloud.cloudDocumentID == "server-1")
        #expect(saved.cloud.cloudVersion == 0)
        #expect(!saved.cloud.cloudSyncDirty)
        #expect(saved.cloud.syncStatus == .clean)
        #expect(try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: "local-1")?.id == "local-1")
        #expect(try await coordinator.disableSync(userID: "user-1", regionID: "region-1", canvasID: "local-1")?.id == "local-1")
    }

    @Test func reconcileCachesRemoteDocsAndRestoresOnlySelectedPlan() async throws {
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
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            remoteCacheStore: GeoJSONRemoteCacheStore(filesDirectoryURL: directory),
            nowProvider: { 2_000 }
        )

        let result = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        #expect(result.downloadedDocumentCount == 0)
        #expect(result.remoteMissingCount == 1)
        #expect(api.downloadCallCount == 0)
        let missing = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "doc-missing"))
        #expect(missing.cloud.deleteState == .remoteMissing)
        #expect(missing.cloud.syncStatus == .localOnly)
        #expect(!missing.cloud.syncEnabled)
        let remote = try #require(try await coordinator.cloudOnlyPlans(userID: "user-1").first?.summary)
        let restored = try await coordinator.restoreCloudOnlyPlan(userID: "user-1", summary: remote)
        #expect(api.downloadCallCount == 1)
        #expect(restored.id == "doc-remote")
        #expect(restored.cloud.syncStatus == .clean)
        #expect(restored.cloud.cloudVersion == 4)
        #expect(restored.cloud.cloudSizeBytes == 4_096)
        #expect(restored.publish.publishedSlug == "remote-ridge-a1")
        #expect(restored.publish.isPublished)
        #expect(try await coordinator.cloudOnlyPlans(userID: "user-1").isEmpty)
    }

    @Test func loadingCloudOnlyPlanForDisplayDoesNotPersistCanvas() async throws {
        let store = InMemorySavedCanvasStore()
        let api = FakeGeoJSONPrivateCloudDataSource(
            downloads: [
                "doc-remote": sampleGeoJSON(
                    regionID: "region-9",
                    canvasName: "Remote ridge",
                    featureID: "poi-9"
                )
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            nowProvider: { 2_000 }
        )
        let summary = GeoJSONPrivateDocumentListItem(
            documentID: "doc-remote",
            name: "Remote ridge",
            version: 4,
            sizeBytes: 4_096,
            publishedSlug: nil
        )

        let payload = try await coordinator.loadCloudOnlyPlanPayload(
            summary: summary,
            fallbackRegionID: nil
        )

        #expect(payload.regionID == "region-9")
        #expect(payload.canvasName == "Remote ridge")
        #expect(payload.drawings.count == 1)
        #expect(try store.loadAllCanvases(userID: "user-1").isEmpty)
    }

    @Test func savingCloudOnlyPlanUpdatesOriginalCloudDocument() async throws {
        let store = InMemorySavedCanvasStore()
        let summary = GeoJSONPrivateDocumentListItem(
            documentID: "cloud-plan",
            name: "Cloud plan",
            version: 3,
            sizeBytes: 4_096,
            publishedSlug: nil
        )
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [summary]),
            updateResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "cloud-plan",
                version: 4,
                created: false
            )
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            scheduleTask: { _ in },
            nowProvider: { 2_000 },
            uuidProvider: { "local-copy" }
        )

        let saved = try coordinator.saveCloudOnlyCanvasAndScheduleSync(
            userID: "user-1",
            regionID: "region-1",
            source: CloudOnlyPlanSource(summary: summary),
            name: "Edited cloud plan",
            notes: "",
            drawings: []
        )

        #expect(saved.id == "local-copy")
        #expect(saved.cloud.cloudDocumentID == "cloud-plan")
        #expect(saved.cloud.cloudVersion == 3)
        #expect(saved.cloud.syncStatus == .dirty)
        _ = try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: saved.id)
        #expect(api.createCallCount == 0)
        #expect(api.updatedDocumentIDs == ["cloud-plan"])
    }

    @Test func creatingCanvasCopyDropsCloudAndPublishMetadata() throws {
        let store = InMemorySavedCanvasStore()
        let source = SavedCanvas(
            id: "source-plan",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Original", notes: "Keep these notes"),
            createdAtEpochMilliseconds: 1_000,
            updatedAtEpochMilliseconds: 1_000,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "cloud-source",
                cloudVersion: 4,
                ownerUserID: "user-1",
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(
                publishedDocumentID: "published-1",
                publishedSlug: "original-plan",
                publishedTitle: "Published original"
            )
        )
        try store.saveCanvas(source)
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: FakeGeoJSONPrivateCloudDataSource(),
            scheduleTask: { _ in },
            nowProvider: { 2_000 },
            uuidProvider: { "copy-plan" }
        )

        let copied = try coordinator.createCanvasCopyAndScheduleSync(
            userID: "user-1",
            source: source,
            name: "Original - Copy",
            enableSync: false
        )

        #expect(copied.id == "copy-plan")
        #expect(copied.name == "Original - Copy")
        #expect(copied.notes == "Keep these notes")
        #expect(!copied.cloud.syncEnabled)
        #expect(copied.cloud.cloudDocumentID == nil)
        #expect(!copied.publish.isPublished)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "source-plan") == source)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "copy-plan") != nil)
    }

    @Test func creatingCanvasCopyCanEnableFreshSync() throws {
        let store = InMemorySavedCanvasStore()
        let source = SavedCanvas(
            id: "source-plan",
            userID: "user-1",
            regionID: "region-1",
            info: CanvasInfo(title: "Original", notes: "notes"),
            createdAtEpochMilliseconds: 1_000,
            updatedAtEpochMilliseconds: 1_000,
            drawings: [],
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "cloud-source",
                cloudVersion: 4,
                ownerUserID: "user-1",
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(publishedDocumentID: "published-1")
        )
        try store.saveCanvas(source)
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: FakeGeoJSONPrivateCloudDataSource(),
            scheduleTask: { _ in },
            nowProvider: { 2_000 },
            uuidProvider: { "copy-plan" }
        )

        let copied = try coordinator.createCanvasCopyAndScheduleSync(
            userID: "user-1",
            source: source,
            name: "Original - Copy",
            enableSync: true
        )

        #expect(copied.cloud.syncEnabled)
        #expect(copied.cloud.cloudDocumentID == nil)
        #expect(copied.cloud.cloudSyncDirty)
        #expect(copied.cloud.syncStatus == .dirty)
        #expect(!copied.publish.isPublished)
    }

    @Test func savingNewCanvasWithSyncCreatesNewCloudDocument() async throws {
        let store = InMemorySavedCanvasStore()
        let api = FakeGeoJSONPrivateCloudDataSource()
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            scheduleTask: { _ in },
            nowProvider: { 2_000 },
            uuidProvider: { "local-copy" }
        )

        let saved = try await coordinator.saveCanvasAndScheduleSync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: nil,
            name: "Copy",
            drawings: [],
            syncNewCanvas: true
        )

        #expect(saved.cloud.syncEnabled)
        #expect(saved.cloud.syncStatus == .dirty)
        _ = try await coordinator.retrySync(userID: "user-1", regionID: "region-1", canvasID: saved.id)
        #expect(api.createCallCount == 1)
        #expect(api.updatedDocumentIDs.isEmpty)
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

    @Test func outOfDatePromptOffersOnlySync() throws {
        let canvas = sampleCanvas(
            id: "doc-update",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-update",
                cloudVersion: 1,
                cloudSyncDirty: false,
                syncStatus: .outOfDate
            )
        )

        let prompt = try #require(toGeoJSONSyncConflictPrompt(savedCanvas: canvas))

        #expect(prompt.title == "Update available")
        #expect(prompt.actions.map(\.label) == ["Sync"])
        #expect(prompt.actions.map(\.action) == [.syncLocal])
    }

    @Test func applyAvailableUpdateDownloadsRemoteAndMarksCanvasClean() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "doc-update",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-update",
                cloudVersion: 1,
                cloudSyncDirty: false,
                syncStatus: .outOfDate
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [
                GeoJSONPrivateDocumentListItem(
                    documentID: "doc-update",
                    name: "Remote",
                    version: 2,
                    sizeBytes: 2_048,
                    publishedSlug: nil
                )
            ]),
            downloads: [
                "doc-update": sampleGeoJSON(
                    regionID: "region-1",
                    canvasName: "Updated remote",
                    featureID: "remote-feature"
                )
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        let updated = try #require(
            try await coordinator.applyAvailableUpdate(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "doc-update"
            )
        )

        #expect(updated.name == "Updated remote")
        #expect(updated.drawings.map(\.id) == ["remote-feature"])
        #expect(updated.cloud.cloudVersion == 2)
        #expect(!updated.cloud.cloudSyncDirty)
        #expect(updated.cloud.syncStatus == .clean)
        #expect(api.requestedDownloadTokens.count == 1)
        #expect(api.requestedDownloadTokens[0].0 == "doc-update")
        #expect(api.requestedDownloadTokens[0].1 == nil)
    }

    @Test func disableSyncForPublishedDocClearsCloudAndPublishState() async throws {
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
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let remoteCacheStore = GeoJSONRemoteCacheStore(filesDirectoryURL: directory)
        try remoteCacheStore.save(
            GeoJSONRemoteCache(
                inferenceContextKey: "",
                entries: [
                    GeoJSONRemoteCacheEntry(
                        summary: GeoJSONPrivateDocumentListItem(documentID: "doc-7", name: "Plan", version: 1, sizeBytes: 1, publishedSlug: nil),
                        geometryKey: "",
                        inferredRegionID: "region-1",
                        isRegionUnmatched: false
                    )
                ]
            ),
            userID: "user-1"
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            remoteCacheStore: remoteCacheStore,
            nowProvider: { 9_000 }
        )

        let updated = try await coordinator.disableSync(userID: "user-1", regionID: "region-1", canvasID: "doc-7")

        #expect(api.deletedDocumentIDs == ["doc-7"])
        #expect(try remoteCacheStore.load(userID: "user-1").entries.isEmpty)
        #expect(updated?.cloud == SavedCanvasCloudState())
        #expect(updated?.publish == SavedCanvasPublishState())
    }

    @Test func enableSyncAfterPublishedDeleteCreatesNewPrivateDocument() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "local-reenable",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "deleted-doc",
                syncStatus: .clean
            ),
            publish: SavedCanvasPublishState(publishedDocumentID: "deleted-published")
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            createResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "new-doc",
                version: 0,
                created: true
            )
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.disableSync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "local-reenable"
        )
        let updated = try await coordinator.enableSync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "local-reenable"
        )
        _ = try await coordinator.retrySync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "local-reenable"
        )

        #expect(updated?.cloud.cloudDocumentID == nil)
        #expect(api.createCallCount == 1)
        #expect(api.updatedDocumentIDs.isEmpty)
        let saved = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "local-reenable"))
        #expect(saved.cloud.cloudDocumentID == "new-doc")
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

    @Test func restrictedConflictDoesNotOfferOrAllowCopyAndSync() async throws {
        let store = InMemorySavedCanvasStore()
        let restrictedCanvas = sampleCanvas(
            id: "doc-restricted",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "doc-restricted",
                cloudVersion: 1,
                restrictions: [geoJSONDocumentRestrictionCopy],
                cloudSyncDirty: true,
                syncStatus: .conflict
            )
        )
        try store.saveCanvas(restrictedCanvas)

        let prompt = try #require(toGeoJSONSyncConflictPrompt(savedCanvas: restrictedCanvas))
        #expect(!prompt.actions.map(\.label).contains("Copy and sync"))

        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [
                GeoJSONPrivateDocumentListItem(
                    documentID: "doc-restricted",
                    name: "Remote",
                    version: 2,
                    restrictions: [geoJSONDocumentRestrictionCopy],
                    sizeBytes: 100,
                    publishedSlug: nil
                )
            ])
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            nowProvider: { 3_000 },
            uuidProvider: { "copy-should-not-exist" }
        )

        do {
            _ = try await coordinator.resolveConflict(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "doc-restricted",
                action: .copyAndSync
            )
            Issue.record("Expected restricted copy-and-sync to fail")
        } catch GeoJSONSharedPlanError.copyRestricted {
            // Expected.
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(
            try store.loadCanvas(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "copy-should-not-exist"
            ) == nil
        )
    }

    @Test func savingViewerLinkedCanvasCreatesIndependentSyncedCopy() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "shared-viewer",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-doc",
                cloudVersion: 2,
                cloudSizeBytes: 100,
                ownerUserID: "owner-1",
                permission: .viewer,
                cloudSyncDirty: false,
                syncStatus: .clean
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            createResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "copy-doc",
                version: 0,
                created: true
            )
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            scheduleTask: { _ in },
            nowProvider: { 6_000 },
            uuidProvider: { "viewer-copy" }
        )

        let copy = try await coordinator.saveCanvasAndScheduleSync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "shared-viewer",
            name: "Viewer copy",
            drawings: [],
            syncNewCanvas: true
        )

        #expect(copy.id == "viewer-copy")
        #expect(copy.cloud.cloudDocumentID == nil)
        #expect(copy.cloud.syncEnabled)
        #expect(copy.cloud.syncStatus == .dirty)
        let original = try #require(
            try store.loadCanvas(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "shared-viewer"
            )
        )
        #expect(original.cloud.cloudDocumentID == "shared-doc")
        #expect(original.cloud.permission == .viewer)
        #expect(api.updatedDocumentIDs.isEmpty)
    }

    @Test func restrictedViewerCanvasCannotCreateIndependentCopy() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "shared-viewer-restricted",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-doc",
                cloudVersion: 2,
                cloudSizeBytes: 100,
                ownerUserID: "owner-1",
                permission: .viewer,
                restrictions: [geoJSONDocumentRestrictionCopy],
                cloudSyncDirty: false,
                syncStatus: .clean
            )
        ))
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: FakeGeoJSONPrivateCloudDataSource(),
            scheduleTask: { _ in },
            nowProvider: { 6_000 },
            uuidProvider: { "viewer-copy" }
        )

        do {
            _ = try await coordinator.saveCanvasAndScheduleSync(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "shared-viewer-restricted",
                name: "Viewer copy",
                drawings: [],
                syncNewCanvas: true
            )
            Issue.record("Expected restricted viewer copy to fail")
        } catch GeoJSONSharedPlanError.copyRestricted {
            // Expected.
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(
            try store.loadCanvas(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "viewer-copy"
            ) == nil
        )
    }

    @Test func serverVersionConflictTransitionsDirectlyToConflictState() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "shared-edit",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-edit",
                cloudVersion: 4,
                cloudSizeBytes: 100,
                ownerUserID: "owner-1",
                permission: .editor,
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let remote = GeoJSONPrivateDocumentListItem(
            documentID: "shared-edit",
            ownerUserID: "owner-1",
            name: "Shared edit",
            version: 4,
            permission: .editor,
            sizeBytes: 100
        )
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [remote]),
            updateError: GeoJSONHTTPError.conflict(statusCode: 409, responseBody: Data())
        )
        let coordinator = GeoJSONSyncCoordinator(
            canvasStore: store,
            cloudDataSource: api,
            nowProvider: { 7_000 }
        )

        let result = try await coordinator.retrySync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "shared-edit"
        )

        #expect(result?.cloud.syncStatus == .conflict)
        #expect(result?.cloud.syncErrorCode == nil)
        #expect(result?.cloud.cloudSyncDirty == true)
        let saved = try #require(
            try store.loadCanvas(
                userID: "user-1",
                regionID: "region-1",
                canvasID: "shared-edit"
            )
        )
        #expect(saved.cloud.syncStatus == .conflict)
        #expect(saved.cloud.syncErrorCode == nil)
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

    @Test func reconcileValidLinkOnlyPlanAbsentFromDirectListKeepsIt() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "link-doc",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-doc",
                cloudVersion: 2,
                ownerUserID: "owner-1",
                permission: .viewer,
                shareToken: "share-token",
                syncStatus: .clean
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(details: [
            "link-doc": privateDetail(
                documentID: "link-doc",
                version: 2,
                permission: .viewer
            )
        ])
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        let result = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        #expect(result.revokedShareLinkCount == 0)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "link-doc")?.cloud.shareToken == "share-token")
        #expect(api.requestedDetailTokens.count == 1)
        #expect(api.requestedDetailTokens[0].0 == "link-doc")
        #expect(api.requestedDetailTokens[0].1 == "share-token")
    }

    @Test func reconcileOfflineLinkValidationKeepsCachedPlan() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "link-doc",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-doc",
                cloudVersion: 2,
                ownerUserID: "owner-1",
                permission: .editor,
                shareToken: "share-token",
                syncStatus: .clean
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            detailError: GeoJSONHTTPError.networkFailure(underlying: URLError(.notConnectedToInternet))
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        let retained = try #require(try store.loadCanvas(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "link-doc"
        ))
        #expect(retained.cloud.shareToken == "share-token")
    }

    @Test func reconcileRevokedLinkWithoutDirectAccessRemovesPlan() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "link-doc",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-doc",
                cloudVersion: 2,
                ownerUserID: "owner-1",
                permission: .viewer,
                shareToken: "share-token",
                syncStatus: .clean
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            detailError: GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data())
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        let result = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        #expect(result.revokedShareLinkCount == 1)
        #expect(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "link-doc") == nil)
        #expect(result.userMessage == "This share link has expired or been revoked.")
    }

    @Test func revokedTokenFallsBackToDirectMembership() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "shared-doc",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "shared-doc",
                cloudVersion: 4,
                ownerUserID: "owner-1",
                permission: .editor,
                shareToken: "share-token",
                directPermission: .viewer,
                syncStatus: .clean
            )
        ))
        let direct = GeoJSONPrivateDocumentListItem(
            documentID: "shared-doc",
            ownerUserID: "owner-1",
            name: "Shared",
            version: 4,
            permission: .viewer,
            sizeBytes: 100
        )
        let api = FakeGeoJSONPrivateCloudDataSource(
            listResponse: GeoJSONPrivateDocumentListResponse(documents: [direct]),
            detailError: GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data())
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.reconcileLibraryCanvases(userID: "user-1")

        let fallback = try #require(try store.loadCanvas(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "shared-doc"
        ))
        #expect(fallback.cloud.shareToken == nil)
        #expect(fallback.cloud.directPermission == nil)
        #expect(fallback.effectiveCloudPermission == .viewer)
    }

    @Test func linkEditorSyncDoesNotRequireDirectListAvailability() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "link-edit",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-edit",
                cloudVersion: 3,
                ownerUserID: "owner-1",
                permission: .editor,
                shareToken: "editor-token",
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            listError: GeoJSONHTTPError.networkFailure(
                underlying: URLError(.notConnectedToInternet)
            ),
            updateResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "link-edit",
                version: 4,
                created: false
            ),
            details: [
                "link-edit": privateDetail(
                    documentID: "link-edit",
                    version: 3,
                    permission: .editor
                )
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.retrySync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "link-edit"
        )

        #expect(api.updatedDocumentIDs == ["link-edit"])
        #expect(api.updateShareTokens == ["editor-token"])
    }

    @Test func linkEditorSyncWritesWithToken() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "link-edit",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-edit",
                cloudVersion: 3,
                ownerUserID: "owner-1",
                permission: .editor,
                shareToken: "editor-token",
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            updateResponse: GeoJSONPrivateDocumentUpsertResponse(
                documentID: "link-edit",
                version: 4,
                created: false
            ),
            details: [
                "link-edit": privateDetail(
                    documentID: "link-edit",
                    version: 3,
                    permission: .editor
                )
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.retrySync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "link-edit"
        )

        #expect(api.updatedDocumentIDs == ["link-edit"])
        #expect(api.updateShareTokens.count == 1)
        #expect(api.updateShareTokens[0] == "editor-token")
    }

    @Test func linkViewerNeverUploadsAndDownloadsWithToken() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "link-view",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-view",
                cloudVersion: 3,
                ownerUserID: "owner-1",
                permission: .viewer,
                shareToken: "viewer-token",
                cloudSyncDirty: true,
                syncStatus: .dirty
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(
            downloads: [
                "link-view": sampleGeoJSON(
                    regionID: "region-1",
                    canvasName: "Remote",
                    featureID: "feature-1"
                )
            ],
            details: [
                "link-view": privateDetail(
                    documentID: "link-view",
                    version: 3,
                    permission: .viewer
                )
            ]
        )
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        _ = try await coordinator.retrySync(
            userID: "user-1",
            regionID: "region-1",
            canvasID: "link-view"
        )

        #expect(api.updatedDocumentIDs.isEmpty)
        #expect(api.requestedDownloadTokens.count == 1)
        #expect(api.requestedDownloadTokens[0].1 == "viewer-token")
    }

    @Test func openShareLinkReusesExistingRemoteDocumentWithoutDuplicate() async throws {
        let store = InMemorySavedCanvasStore()
        try store.saveCanvas(sampleCanvas(
            id: "local-existing",
            cloud: SavedCanvasCloudState(
                syncEnabled: true,
                cloudDocumentID: "link-doc",
                cloudVersion: 1,
                ownerUserID: "owner-1",
                permission: .viewer,
                shareToken: "old-token",
                syncStatus: .clean
            )
        ))
        let api = FakeGeoJSONPrivateCloudDataSource(details: [
            "link-doc": privateDetail(
                documentID: "link-doc",
                version: 2,
                permission: .editor,
                geoJSON: sampleGeoJSON(
                    regionID: "region-1",
                    canvasName: "Opened",
                    featureID: "feature-1"
                )
            )
        ])
        let coordinator = GeoJSONSyncCoordinator(canvasStore: store, cloudDataSource: api)

        let opened = try await coordinator.openShareLink(
            userID: "user-1",
            link: PendingGeoJSONShareLink(documentID: "link-doc", token: "new-token")
        )

        #expect(opened.id == "local-existing")
        #expect(opened.cloud.shareToken == "new-token")
        #expect(opened.effectiveCloudPermission == .editor)
        #expect(opened.cloud.owner?.displayName == "Plan Owner")
        #expect(opened.cloud.owner?.avatarPath == "owner-1/avatar.webp")
        #expect(try store.loadAllCanvases(userID: "user-1").count == 1)
    }

    private func privateDetail(
        documentID: String,
        version: Int,
        permission: GeoJSONDocumentPermission,
        geoJSON: String? = nil
    ) -> GeoJSONPrivateDocumentDetail {
        GeoJSONPrivateDocumentDetail(
            documentID: documentID,
            owner: GeoJSONDocumentMemberUser(
                userID: "owner-1",
                username: "owner",
                displayName: "Plan Owner",
                avatarPath: "owner-1/avatar.webp"
            ),
            name: "Shared",
            version: version,
            permission: permission,
            sizeBytes: 100,
            bbox: nil,
            centroid: nil,
            createdAt: "2026-09-24T00:00:00Z",
            updatedAt: "2026-09-25T00:00:00Z",
            publishedSlug: nil,
            geoJSON: geoJSON ?? sampleGeoJSON(
                regionID: "region-1",
                canvasName: "Shared",
                featureID: "feature-1"
            )
        )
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

    func deleteCanvas(userID: String, regionID: String, canvasID: String) throws {
        guard let canvas = canvases[canvasID],
              canvas.userID == userID,
              canvas.regionID == regionID else {
            return
        }
        canvases.removeValue(forKey: canvasID)
    }
}

private final class FakeGeoJSONPrivateCloudDataSource: GeoJSONPrivateCloudDataSource {
    var listResponse: GeoJSONPrivateDocumentListResponse
    var listError: Error?
    var createResponse: GeoJSONPrivateDocumentUpsertResponse
    var updateResponse: GeoJSONPrivateDocumentUpsertResponse
    var downloads: [String: String]
    var details: [String: GeoJSONPrivateDocumentDetail]
    var detailError: Error?
    var createError: Error?
    var updateError: Error?
    var deleteError: Error?

    private(set) var createCallCount = 0
    private(set) var downloadCallCount = 0
    private(set) var updatedDocumentIDs: [String] = []
    private(set) var deletedDocumentIDs: [String] = []
    private(set) var requestedDetailTokens: [(String, String?)] = []
    private(set) var requestedDownloadTokens: [(String, String?)] = []
    private(set) var updateShareTokens: [String?] = []

    init(
        listResponse: GeoJSONPrivateDocumentListResponse = GeoJSONPrivateDocumentListResponse(documents: []),
        listError: Error? = nil,
        createResponse: GeoJSONPrivateDocumentUpsertResponse = GeoJSONPrivateDocumentUpsertResponse(documentID: "created-doc", version: 0, created: true),
        updateResponse: GeoJSONPrivateDocumentUpsertResponse = GeoJSONPrivateDocumentUpsertResponse(documentID: "updated-doc", version: 9, created: false),
        downloads: [String: String] = [:],
        details: [String: GeoJSONPrivateDocumentDetail] = [:],
        detailError: Error? = nil,
        createError: Error? = nil,
        updateError: Error? = nil,
        deleteError: Error? = nil
    ) {
        self.listResponse = listResponse
        self.listError = listError
        self.createResponse = createResponse
        self.updateResponse = updateResponse
        self.downloads = downloads
        self.details = details
        self.detailError = detailError
        self.createError = createError
        self.updateError = updateError
        self.deleteError = deleteError
    }

    func listPrivateDocuments() async throws -> GeoJSONPrivateDocumentListResponse {
        if let listError {
            throw listError
        }
        return listResponse
    }

    func getPrivateDocumentDetail(
        documentID: String,
        shareToken: String?
    ) async throws -> GeoJSONPrivateDocumentDetail {
        requestedDetailTokens.append((documentID, shareToken))
        if let detailError {
            throw detailError
        }
        guard let detail = details[documentID] else {
            throw StubFailure(message: "Missing detail for \(documentID)")
        }
        return detail
    }

    func downloadPrivateDocumentGeoJSON(documentID: String) async throws -> String {
        try await downloadPrivateDocumentGeoJSON(documentID: documentID, shareToken: nil)
    }

    func downloadPrivateDocumentGeoJSON(
        documentID: String,
        shareToken: String?
    ) async throws -> String {
        downloadCallCount += 1
        requestedDownloadTokens.append((documentID, shareToken))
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

    func updatePrivateDocument(
        documentID: String,
        geoJSON: String,
        expectedVersion: Int?
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        try await updatePrivateDocument(
            documentID: documentID,
            geoJSON: geoJSON,
            expectedVersion: expectedVersion,
            shareToken: nil
        )
    }

    func updatePrivateDocument(
        documentID: String,
        geoJSON: String,
        expectedVersion: Int?,
        shareToken: String?
    ) async throws -> GeoJSONPrivateDocumentUpsertResponse {
        updatedDocumentIDs.append(documentID)
        updateShareTokens.append(shareToken)
        if let updateError {
            throw updateError
        }
        return updateResponse
    }

    func deletePrivateDocument(documentID: String, expectedVersion: Int?) async throws {
        if let deleteError {
            throw deleteError
        }
        deletedDocumentIDs.append(documentID)
    }
}
