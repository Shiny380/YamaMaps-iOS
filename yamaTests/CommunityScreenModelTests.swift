import Foundation
import Testing
@testable import yama

@MainActor
struct CommunityScreenModelTests {
    @Test func modelStartsWithUnresolvedContext() {
        let model = CommunityScreenModel(
            publishedDataSource: FakeCommunityPublishedDataSource(),
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        #expect(model.isContextLoading)
        #expect(model.signedOut == false)
        #expect(model.hasLoadedOnce == false)
    }

    @Test func signedInContextCanApplyWithoutImmediateLoad() async {
        let api = FakeCommunityPublishedDataSource()
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil, loadIfNeeded: false)

        #expect(model.isContextLoading == false)
        #expect(model.signedOut == false)
        #expect(model.items.isEmpty)
        #expect(model.hasLoadedOnce == false)
        #expect(api.listQueries.isEmpty)
    }

    @Test func signedOutContextSkipsLoading() async {
        let api = FakeCommunityPublishedDataSource()
        let store = FakeCommunityCanvasStore()
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: store,
            queueMapOpenRequest: { _ in nil as String? }
        )

        await model.updateContext(userID: nil, currentRegionFilter: nil)

        #expect(model.signedOut)
        #expect(model.items.isEmpty)
        #expect(model.loadState == .idle)
        #expect(api.listQueries.isEmpty)
    }

    @Test func signedOutContextClearsTransientCommunityState() async {
        let detail = samplePublishedDetail(slug: "slug-1")
        let api = FakeCommunityPublishedDataSource(details: ["slug-1": detail])
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil, loadIfNeeded: false)
        model.showReportSheet(slug: "slug-1", title: "Plan")
        model.openInfoSheet(slug: "slug-1")
        model.noticeMessage = "notice"
        await Task.yield()
        await Task.yield()

        await model.updateContext(userID: nil, currentRegionFilter: nil, loadIfNeeded: false)

        #expect(model.signedOut)
        #expect(model.loadState == .idle)
        #expect(model.infoSheetState == nil)
        #expect(model.reportSheetState == nil)
        #expect(model.noticeMessage == nil)
        #expect(model.ownedPublishedSlugs.isEmpty)
    }

    @Test func regionFilterStartsDisabledByDefault() {
        let model = CommunityScreenModel(
            publishedDataSource: FakeCommunityPublishedDataSource(),
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        #expect(model.useRegionFilter == false)
        #expect(model.effectiveRegionFilter == nil)
    }

    @Test func openInfoSheetLoadsPublishedDetail() async throws {
        let detail = samplePublishedDetail(slug: "slug-1")
        let api = FakeCommunityPublishedDataSource(details: ["slug-1": detail])
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        model.openInfoSheet(slug: "slug-1")
        await Task.yield()
        await Task.yield()

        let state = try #require(model.infoSheetState)
        #expect(state.isLoading == false)
        #expect(state.detail?.slug == "slug-1")
    }

    @Test func savePublishedDocumentToLocalBlocksOwnedSlug() async {
        let store = FakeCommunityCanvasStore(canvases: [
            SavedCanvas(
                id: "canvas-1",
                userID: "user-1",
                regionID: "region-1",
                info: CanvasInfo(title: "Owned", notes: ""),
                createdAtEpochMilliseconds: 1,
                updatedAtEpochMilliseconds: 2,
                drawings: [],
                publish: SavedCanvasPublishState(publishedDocumentID: "published-1", publishedSlug: "slug-1")
            )
        ])
        let model = CommunityScreenModel(
            publishedDataSource: FakeCommunityPublishedDataSource(),
            canvasStore: store,
            queueMapOpenRequest: { _ in nil as String? }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil)
        await model.savePublishedDocumentToLocal(slug: "slug-1")

        #expect(store.savedPayloads.isEmpty)
        #expect(model.noticeMessage == "Can't save your own published plan to local.")
    }

    @Test func openPublishedDocumentOnMapEmitsPendingRequest() async {
        var queuedRequest: PendingCommunityMapOpenRequest?
        let author = GeoJSONPublishedAuthor(
            userID: "user-1",
            username: "dan",
            displayName: "Daniel",
            avatarPath: "user-1/avatar.webp"
        )
        let api = FakeCommunityPublishedDataSource(
            details: ["slug-1": samplePublishedDetail(slug: "slug-1", author: author)]
        )
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: {
                queuedRequest = $0
                return nil as String?
            }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil)
        model.beginOpenPublishedDocumentOnMap(slug: "slug-1")
        await Task.yield()
        await Task.yield()

        #expect(queuedRequest?.requestToken == 1)
        #expect(queuedRequest?.regionID == "region-42")
        #expect(queuedRequest?.title == "Title slug-1")
        #expect(queuedRequest?.author == author)
    }

    @Test func signedOutContextCancelsPendingCommunityMapOpen() async {
        var queuedRequest: PendingCommunityMapOpenRequest?
        let api = FakeCommunityPublishedDataSource(details: ["slug-1": samplePublishedDetail(slug: "slug-1")])
        api.onGetPublishedDocument = { slug in
            try? await Task.sleep(for: .milliseconds(100))
            return samplePublishedDetail(slug: slug)
        }
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: {
                queuedRequest = $0
                return nil as String?
            }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil)
        model.beginOpenPublishedDocumentOnMap(slug: "slug-1")
        await Task.yield()

        await model.updateContext(userID: nil, currentRegionFilter: nil, loadIfNeeded: false)
        try? await Task.sleep(for: .milliseconds(150))

        #expect(queuedRequest == nil)
        #expect(model.activeActionSlug == nil)
        #expect(model.noticeMessage == nil)
        #expect(model.signedOut)
    }

    @Test func submitReportClearsSheetOnSuccess() async {
        let api = FakeCommunityPublishedDataSource()
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        model.showReportSheet(slug: "slug-1", title: "Plan")
        model.updateReportReason(.privacy)
        model.updateReportDetails("details")
        await model.submitReport()

        #expect(api.reportRequests.count == 1)
        #expect(api.reportRequests[0].slug == "slug-1")
        #expect(api.reportRequests[0].requestBody.reason == .privacy)
        #expect(model.reportSheetState == nil)
        #expect(model.noticeMessage == "Report submitted.")
    }

    @Test func deferredContextReloadRunsWhenLoadLaterRequested() async {
        let api = FakeCommunityPublishedDataSource()
        api.onListPublishedDocuments = { query in
            GeoJSONPublishedDocumentListResponse(
                documents: [sampleListItem(slug: "slug-1")],
                limit: query.limit,
                offset: query.offset
            )
        }
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil, loadIfNeeded: false)
        #expect(api.listQueries.isEmpty)

        await model.updateContext(userID: "user-1", currentRegionFilter: nil, loadIfNeeded: true)

        #expect(api.listQueries.count == 1)
        #expect(model.items.map(\.slug) == ["slug-1"])
    }

    @Test func listLoadUsesCachedAuthorAvatar() async {
        let avatarPath = "user-1/avatar.webp"
        let avatarData = Data([1, 2, 3])
        let avatars = FakeCommunityAvatarDataSource(
            cached: [avatarPath: avatarData]
        )
        let api = FakeCommunityPublishedDataSource()
        api.onListPublishedDocuments = { query in
            GeoJSONPublishedDocumentListResponse(
                documents: [
                    sampleListItem(
                        slug: "slug-1",
                        author: GeoJSONPublishedAuthor(
                            userID: "user-1",
                            username: "dan",
                            displayName: "Daniel",
                            avatarPath: avatarPath
                        )
                    )
                ],
                limit: query.limit,
                offset: query.offset
            )
        }
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            avatarDataSource: avatars,
            queueMapOpenRequest: { _ in nil as String? }
        )

        await model.updateContext(userID: "user-1", currentRegionFilter: nil)

        #expect(model.avatarData(path: avatarPath) == avatarData)
        #expect(avatars.refreshPaths.isEmpty)
    }

    @Test func newerListReloadWinsOverOlderStaleResponse() async {
        let filterBBox = GeoJSONBoundingBox(minLongitude: 1, minLatitude: 2, maxLongitude: 3, maxLatitude: 4)
        let filter = CommunityRegionFilter(
            regionID: "region-1",
            label: "Region One",
            bbox: filterBBox
        )
        let api = FakeCommunityPublishedDataSource()
        api.onListPublishedDocuments = { query in
            if query.bbox != nil {
                try? await Task.sleep(for: .milliseconds(150))
                return GeoJSONPublishedDocumentListResponse(documents: [], limit: query.limit, offset: query.offset)
            }
            try? await Task.sleep(for: .milliseconds(20))
            return GeoJSONPublishedDocumentListResponse(
                documents: [sampleListItem(slug: "slug-1")],
                limit: query.limit,
                offset: query.offset
            )
        }
        let model = CommunityScreenModel(
            publishedDataSource: api,
            canvasStore: FakeCommunityCanvasStore(),
            queueMapOpenRequest: { _ in nil as String? }
        )

        model.updateUseRegionFilter(true)
        let firstLoad = Task {
            await model.updateContext(userID: "user-1", currentRegionFilter: filter)
        }
        await Task.yield()
        model.updateUseRegionFilter(false)
        try? await Task.sleep(for: .milliseconds(250))
        await firstLoad.value

        #expect(api.listQueries.count == 2)
        #expect(api.listQueries[0].bbox == filterBBox)
        #expect(api.listQueries[1].bbox == nil)
        #expect(model.items.map(\.slug) == ["slug-1"])
        #expect(model.loadErrorMessage == nil)
    }
}

private final class FakeCommunityPublishedDataSource: CommunityPublishedDataSource {
    var listQueries: [GeoJSONPublishedListQuery] = []
    var details: [String: GeoJSONPublishedDocumentDetail]
    var reportRequests: [(slug: String, requestBody: GeoJSONPublishedReportRequest)] = []
    var onListPublishedDocuments: ((GeoJSONPublishedListQuery) async throws -> GeoJSONPublishedDocumentListResponse)?
    var onGetPublishedDocument: ((String) async throws -> GeoJSONPublishedDocumentDetail)?

    init(details: [String: GeoJSONPublishedDocumentDetail] = [:]) {
        self.details = details
    }

    func listPublishedDocuments(query: GeoJSONPublishedListQuery) async throws -> GeoJSONPublishedDocumentListResponse {
        listQueries.append(query)
        if let onListPublishedDocuments {
            return try await onListPublishedDocuments(query)
        }
        return GeoJSONPublishedDocumentListResponse(documents: [], limit: query.limit, offset: query.offset)
    }

    func getPublishedDocument(slug: String) async throws -> GeoJSONPublishedDocumentDetail {
        if let onGetPublishedDocument {
            return try await onGetPublishedDocument(slug)
        }
        if let detail = details[slug] {
            return detail
        }
        throw GeoJSONHTTPError.notFound(statusCode: 404, responseBody: Data())
    }

    func reportPublishedDocument(
        slug: String,
        requestBody: GeoJSONPublishedReportRequest
    ) async throws -> GeoJSONPublishedReportResponse {
        reportRequests.append((slug, requestBody))
        return GeoJSONPublishedReportResponse(reported: true, updatedExisting: false, moderationStatus: "flagged", reportCount: 1)
    }
}

private final class FakeCommunityAvatarDataSource: CommunityAvatarDataSource {
    var cached: [String: Data]
    var refreshed: [String: Data]
    var refreshPaths: [String] = []

    init(
        cached: [String: Data] = [:],
        refreshed: [String: Data] = [:]
    ) {
        self.cached = cached
        self.refreshed = refreshed
    }

    func cachedAvatarData(path: String?) -> Data? {
        guard let path else { return nil }
        return cached[path]
    }

    func refreshAvatarData(path: String) async throws -> Data {
        refreshPaths.append(path)
        return refreshed[path] ?? Data()
    }
}

private final class FakeCommunityCanvasStore: CommunityCanvasLibraryStoring {
    var canvases: [SavedCanvas]
    var savedPayloads: [ImportedCanvasPayload] = []

    init(canvases: [SavedCanvas] = []) {
        self.canvases = canvases
    }

    func loadAllCanvases(userID: String) throws -> [SavedCanvas] {
        canvases.filter { $0.userID == userID }
    }

    func saveCanvas(
        userID: String,
        regionID: String,
        canvasID: String?,
        name: String,
        notes: String,
        drawings: [MapDrawing],
        now: Int64
    ) throws -> SavedCanvas {
        let canvas = SavedCanvas(
            id: canvasID ?? UUID().uuidString,
            userID: userID,
            regionID: regionID,
            info: CanvasInfo(title: name, notes: notes),
            createdAtEpochMilliseconds: 1,
            updatedAtEpochMilliseconds: 1,
            drawings: drawings
        )
        canvases.append(canvas)
        savedPayloads.append(ImportedCanvasPayload(drawings: drawings, canvasName: name, canvasNotes: notes, regionID: regionID, skippedFeatureCount: 0))
        return canvas
    }
}

private func sampleListItem(
    slug: String,
    author: GeoJSONPublishedAuthor? = nil
) -> GeoJSONPublishedDocumentListItem {
    GeoJSONPublishedDocumentListItem(
        slug: slug,
        title: "Title \(slug)",
        description: "Description \(slug)",
        sizeBytes: 256,
        bbox: nil,
        centroid: nil,
        createdAt: "2026-01-01T00:00:00Z",
        updatedAt: "2026-01-02T00:00:00Z",
        author: author
    )
}

private func samplePublishedDetail(
    slug: String,
    author: GeoJSONPublishedAuthor? = nil
) -> GeoJSONPublishedDocumentDetail {
    GeoJSONPublishedDocumentDetail(
        slug: slug,
        title: "Title \(slug)",
        description: "Description \(slug)",
        sizeBytes: 256,
        bbox: nil,
        centroid: nil,
        visibility: .public,
        moderationStatus: nil,
        reportCount: nil,
        createdAt: "2026-01-01T00:00:00Z",
        updatedAt: "2026-01-02T00:00:00Z",
        geoJSON: sampleCommunityGeoJSON(),
        author: author
    )
}

private func sampleCommunityGeoJSON() -> String {
    """
    {
      "type": "FeatureCollection",
      "metadata": { "regionId": "region-42" },
      "features": [
        {
          "type": "Feature",
          "id": "line-1",
          "geometry": { "type": "LineString", "coordinates": [[145.0, -37.0], [145.1, -37.1]] },
          "properties": { "mode": "LINE", "colorHex": "#FF3B30" }
        }
      ]
    }
    """
}
