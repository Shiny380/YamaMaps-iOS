import Foundation
import Testing
@testable import yama

@MainActor
struct CanvasPublishControllerTests {
    @Test func refreshPublishStatePopulatesLocalPublishSnapshot() async throws {
        let canvas = sampleCanvas(cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"))
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource(
            metadataByDocumentID: [
                "doc-1": sampleMetadata(sourceDocumentID: "doc-1", slug: "ridge-line")
            ]
        )

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .refreshPublishState(savedCanvas: canvas)

        #expect(updated.publish.publishedDocumentID == "pub-1")
        #expect(updated.publish.publishedSlug == "ridge-line")
        #expect(updated.publish.publishedVisibility == "public")
        #expect(updated.publish.publishedSizeBytes == 42)
        let stored = try #require(try store.loadCanvas(userID: "user-1", regionID: "region-1", canvasID: "canvas-1"))
        #expect(stored.publish == updated.publish)
    }

    @Test func refreshPublishStateClearsSnapshotWhenPublishMetadataMissing() async throws {
        let canvas = sampleCanvas(
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-1", publishedSlug: "old-slug")
        )
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource(
            metadataErrorsByDocumentID: [
                "doc-1": GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data())
            ]
        )

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .refreshPublishState(savedCanvas: canvas)

        #expect(updated.publish == SavedCanvasPublishState())
        #expect(try store.requireCanvas("canvas-1").publish == SavedCanvasPublishState())
    }

    @Test func refreshPublishStateClearsSnapshotWhenNoLinkageExists() async throws {
        let canvas = sampleCanvas(
            cloud: SavedCanvasCloudState(),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-stale", publishedSlug: "stale")
        )
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource()

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .refreshPublishState(savedCanvas: canvas)

        #expect(updated.publish == SavedCanvasPublishState())
        #expect(api.lastMetadataDocumentID == nil)
    }

    @Test func publishDocumentUsesRestorableCloudDocumentIDForSoftDeletedPlans() async throws {
        let canvas = sampleCanvas(
            cloud: SavedCanvasCloudState(
                syncEnabled: false,
                deleteState: .softDeletedPublished,
                restorableCloudDocumentID: "doc-restorable"
            )
        )
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource(
            metadataByDocumentID: [
                "doc-restorable": sampleMetadata(sourceDocumentID: "doc-restorable", slug: "restored-publish", visibility: .unlisted)
            ]
        )
        let controller = CanvasPublishController(canvasStore: store, publishDataSource: api)

        let updated = try await controller.publishDocument(
            savedCanvas: canvas,
            request: GeoJSONPublishUpsertRequest(
                title: "Published",
                description: "Notes",
                visibility: .unlisted
            )
        )

        #expect(api.lastPublishedDocumentID == "doc-restorable")
        #expect(api.lastPublishRequest?.visibility == .unlisted)
        #expect(updated.publish.publishedSlug == "restored-publish")
    }

    @Test func publishDocumentKeepsImmediatePublishMirrorWhenMetadataRefreshFails() async throws {
        let canvas = sampleCanvas(cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"))
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource(
            metadataErrorsByDocumentID: [
                "doc-1": GeoJSONHTTPError.networkFailure(underlying: TestFailure.offline)
            ]
        )

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .publishDocument(
                savedCanvas: canvas,
                request: GeoJSONPublishUpsertRequest(
                    title: "Published",
                    description: "Notes",
                    visibility: .unlisted
                )
            )

        #expect(updated.publish.publishedDocumentID == "pub-1")
        #expect(updated.publish.publishedSlug == "slug-1")
        #expect(updated.publish.publishedSourceVersion == 3)
        #expect(updated.publish.publishedVisibility == "unlisted")
        #expect(try store.requireCanvas("canvas-1").publish == updated.publish)
    }

    @Test func rebuildPublishedSnapshotUsesPublishEndpointWithoutRequestBody() async throws {
        let canvas = sampleCanvas(cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"))
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource(
            metadataByDocumentID: [
                "doc-1": sampleMetadata(sourceDocumentID: "doc-1", slug: "rebuilt")
            ]
        )

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .rebuildPublishedSnapshot(savedCanvas: canvas)

        #expect(api.lastPublishedDocumentID == "doc-1")
        #expect(api.lastPublishRequest == nil)
        #expect(updated.publish.publishedSlug == "rebuilt")
    }

    @Test func patchPublishMetadataRefreshesFullPublishSnapshot() async throws {
        let canvas = sampleCanvas(
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-1", publishedSlug: "old-slug")
        )
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource(
            metadataByDocumentID: [
                "doc-1": sampleMetadata(sourceDocumentID: "doc-1", slug: "fresh-slug", title: "Fresh title")
            ]
        )
        let request = try GeoJSONPublishMetadataPatchRequest(title: "Fresh title")

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .patchPublishMetadata(savedCanvas: canvas, request: request)

        #expect(api.lastPatchedDocumentID == "doc-1")
        #expect(api.lastPatchRequest == request)
        #expect(updated.publish.publishedSlug == "fresh-slug")
        #expect(updated.publish.publishedTitle == "Fresh title")
    }

    @Test func unpublishDocumentClearsPublishStateAndKeepsCloudLinkage() async throws {
        let canvas = sampleCanvas(
            cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"),
            publish: SavedCanvasPublishState(publishedDocumentID: "pub-1", publishedSlug: "slug")
        )
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let api = FakeGeoJSONPublishCloudDataSource()

        let updated = try await CanvasPublishController(canvasStore: store, publishDataSource: api)
            .unpublishDocument(savedCanvas: canvas)

        #expect(api.lastUnpublishedDocumentID == "doc-1")
        #expect(updated.publish == SavedCanvasPublishState())
        #expect(updated.cloud.cloudDocumentID == "doc-1")
    }

    @Test func actionsFailWhenCanvasNoLongerExistsLocally() async throws {
        let canvas = sampleCanvas(cloud: SavedCanvasCloudState(syncEnabled: true, cloudDocumentID: "doc-1"))
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        try store.deleteCanvas(canvasID: "canvas-1")
        let controller = CanvasPublishController(canvasStore: store, publishDataSource: FakeGeoJSONPublishCloudDataSource())

        await #expect(throws: CanvasPublishControllerError.canvasUnavailable) {
            _ = try await controller.refreshPublishState(savedCanvas: canvas)
        }
    }

    @Test func actionsFailWithoutSyncLinkage() async throws {
        let canvas = sampleCanvas(cloud: SavedCanvasCloudState())
        let store = InMemoryPublishCanvasStore(initialCanvas: canvas)
        let controller = CanvasPublishController(canvasStore: store, publishDataSource: FakeGeoJSONPublishCloudDataSource())

        await #expect(throws: CanvasPublishControllerError.missingPrivateSyncLinkage) {
            _ = try await controller.publishDocument(
                savedCanvas: canvas,
                request: GeoJSONPublishUpsertRequest(title: "Published", description: "Notes", visibility: .public)
            )
        }
    }
}

private enum TestFailure: Error {
    case offline
}

private final class InMemoryPublishCanvasStore: SavedCanvasStoring {
    private var canvases: [String: SavedCanvas]

    init(initialCanvas: SavedCanvas) {
        self.canvases = [initialCanvas.id: initialCanvas]
    }

    func loadAllCanvases(userID: String) throws -> [SavedCanvas] {
        canvases.values.filter { $0.userID == userID }
    }

    func loadCanvas(userID: String, regionID: String, canvasID: String) throws -> SavedCanvas? {
        guard let canvas = canvases[canvasID], canvas.userID == userID, canvas.regionID == regionID else {
            return nil
        }
        return canvas
    }

    @discardableResult
    func saveCanvas(_ canvas: SavedCanvas, previousCanvasID: String?) throws -> SavedCanvas {
        if let previousCanvasID {
            canvases.removeValue(forKey: previousCanvasID)
        }
        canvases[canvas.id] = canvas
        return canvas
    }

    func deleteCanvas(canvasID: String) throws {
        canvases.removeValue(forKey: canvasID)
    }

    func requireCanvas(_ canvasID: String) throws -> SavedCanvas {
        try #require(canvases[canvasID])
    }
}

private final class FakeGeoJSONPublishCloudDataSource: GeoJSONPublishCloudDataSource {
    var metadataByDocumentID: [String: GeoJSONPublishMetadata]
    var metadataErrorsByDocumentID: [String: Error]

    private(set) var lastMetadataDocumentID: String?
    private(set) var lastPublishedDocumentID: String?
    private(set) var lastPublishRequest: GeoJSONPublishUpsertRequest?
    private(set) var lastPatchedDocumentID: String?
    private(set) var lastPatchRequest: GeoJSONPublishMetadataPatchRequest?
    private(set) var lastUnpublishedDocumentID: String?

    init(
        metadataByDocumentID: [String: GeoJSONPublishMetadata] = [:],
        metadataErrorsByDocumentID: [String: Error] = [:]
    ) {
        self.metadataByDocumentID = metadataByDocumentID
        self.metadataErrorsByDocumentID = metadataErrorsByDocumentID
    }

    func getPublishMetadata(documentID: String) async throws -> GeoJSONPublishMetadata {
        lastMetadataDocumentID = documentID
        if let error = metadataErrorsByDocumentID[documentID] {
            throw error
        }
        return try #require(metadataByDocumentID[documentID])
    }

    func publishOrRebuildDocument(documentID: String, requestBody: GeoJSONPublishUpsertRequest?) async throws -> GeoJSONPublishUpsertResponse {
        lastPublishedDocumentID = documentID
        lastPublishRequest = requestBody
        return GeoJSONPublishUpsertResponse(
            publishedDocumentID: "pub-1",
            sourceDocumentID: documentID,
            sourceVersion: 3,
            slug: "slug-1",
            visibility: requestBody?.visibility ?? .public,
            created: true
        )
    }

    func patchPublishMetadata(documentID: String, requestBody: GeoJSONPublishMetadataPatchRequest) async throws {
        lastPatchedDocumentID = documentID
        lastPatchRequest = requestBody
    }

    func unpublishDocument(documentID: String) async throws {
        lastUnpublishedDocumentID = documentID
    }
}

private func sampleCanvas(
    cloud: SavedCanvasCloudState,
    publish: SavedCanvasPublishState = SavedCanvasPublishState()
) -> SavedCanvas {
    SavedCanvas(
        id: "canvas-1",
        userID: "user-1",
        regionID: "region-1",
        info: CanvasInfo(title: "Canvas", notes: "Notes"),
        createdAtEpochMilliseconds: 1,
        updatedAtEpochMilliseconds: 2,
        drawings: [],
        cloud: cloud,
        publish: publish
    )
}

private func sampleMetadata(
    sourceDocumentID: String,
    slug: String,
    title: String = "Published",
    visibility: GeoJSONPublishedVisibility = .public
) -> GeoJSONPublishMetadata {
    GeoJSONPublishMetadata(
        id: "pub-1",
        sourceDocumentID: sourceDocumentID,
        sourceVersion: 3,
        userID: "user-1",
        title: title,
        description: "Desc",
        slug: slug,
        sizeBytes: 42,
        bbox: GeoJSONBoundingBox(minLongitude: 148, minLatitude: -35, maxLongitude: 149, maxLatitude: -34),
        centroid: GeoJSONCoordinate(longitude: 148.5, latitude: -34.5),
        visibility: visibility,
        moderationStatus: "approved",
        reportCount: 0,
        createdAt: "2026-06-16T00:00:00Z",
        updatedAt: "2026-06-16T00:00:00Z"
    )
}
