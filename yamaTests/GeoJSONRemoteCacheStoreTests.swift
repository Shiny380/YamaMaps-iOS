import Foundation
import Testing
@testable import yama

@MainActor
struct GeoJSONRemoteCacheStoreTests {
    @Test func roundTripsRemotePlanSummaryAndInference() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = GeoJSONRemoteCache(
            inferenceContextKey: "catalog-1",
            entries: [
                GeoJSONRemoteCacheEntry(
                    summary: summary("one"),
                    geometryKey: "geometry-1",
                    inferredRegionID: "region-1",
                    isRegionUnmatched: false
                ),
                GeoJSONRemoteCacheEntry(
                    summary: summary("two"),
                    geometryKey: "geometry-2",
                    inferredRegionID: nil,
                    isRegionUnmatched: true
                )
            ]
        )
        let store = GeoJSONRemoteCacheStore(filesDirectoryURL: directory)

        try store.save(cache, userID: "user-1")

        #expect(try store.load(userID: "user-1") == cache)
    }

    @Test func upsertRetainsCloudPlanGeometryForLocalOnlyDeletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = GeoJSONRemoteCacheStore(filesDirectoryURL: directory)
        let detailedSummary = summary("plan-1")
        try store.save(
            GeoJSONRemoteCache(
                inferenceContextKey: "catalog-1",
                entries: [
                    GeoJSONRemoteCacheEntry(
                        summary: detailedSummary,
                        geometryKey: geoJSONSummaryGeometryKey(detailedSummary),
                        inferredRegionID: "region-1",
                        isRegionUnmatched: false
                    )
                ]
            ),
            userID: "user-1"
        )

        try store.upsert(
            userID: "user-1",
            summary: GeoJSONPrivateDocumentListItem(
                documentID: "plan-1",
                ownerUserID: "owner-1",
                name: "Plan one",
                version: 1,
                permission: .viewer,
                sizeBytes: 1,
                publishedSlug: nil
            ),
            inferredRegionID: " region-1 "
        )

        let entry = try #require(store.load(userID: "user-1").entries.first)
        #expect(entry.summary.ownerUserID == "owner-1")
        #expect(entry.summary.permission == .viewer)
        #expect(entry.summary.bbox == detailedSummary.bbox)
        #expect(entry.summary.centroid == detailedSummary.centroid)
        #expect(entry.inferredRegionID == "region-1")
        #expect(!entry.isRegionUnmatched)

        let refreshed = updatedGeoJSONRemoteCache(
            existing: try store.load(userID: "user-1"),
            summaries: [entry.summary],
            candidates: [candidate("region-1", north: -34, east: 150, south: -36, west: 148)]
        )
        #expect(refreshed.entries[0].inferredRegionID == "region-1")
    }

    @Test func loadsRemoteCacheWrittenBeforeTimestampsWereAdded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let userID = "user-1"
        let digest = ActivitySyncStore().contentHash(Data(userID.utf8))
        let cacheURL = directory
            .appendingPathComponent("geojson-sync", isDirectory: true)
            .appendingPathComponent("remote-\(digest).json")
        try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("""
        {"inferenceContextKey":"","entries":[{"summary":{"documentID":"plan-1","name":"Plan","version":1,"sizeBytes":10,"publishedSlug":null,"bbox":null,"centroid":null},"geometryKey":"key","inferredRegionID":null,"isRegionUnmatched":false,"regionCatalogFingerprint":null,"inferredRegionBoundsFingerprint":null}]}
        """.utf8).write(to: cacheURL)

        let cache = try GeoJSONRemoteCacheStore(filesDirectoryURL: directory).load(userID: userID)

        #expect(cache.entries[0].summary.createdAt == nil)
        #expect(cache.entries[0].summary.updatedAt == nil)
    }

    @Test func refreshesInferenceWhenGeometryOrCatalogChanges() {
        let initial = updatedGeoJSONRemoteCache(
            existing: .empty,
            summaries: [summary("one")],
            candidates: [candidate("broad", north: -34, east: 150, south: -36, west: 148)]
        )
        #expect(initial.entries[0].inferredRegionID == "broad")

        let offline = updatedGeoJSONRemoteCache(
            existing: initial,
            summaries: [summary("one")],
            candidates: []
        )
        #expect(offline.entries[0].inferredRegionID == "broad")

        let unrelatedCatalogChange = updatedGeoJSONRemoteCache(
            existing: initial,
            summaries: [summary("one")],
            candidates: [
                candidate("broad", north: -34, east: 150, south: -36, west: 148),
                candidate("other", north: 1, east: 1, south: 0, west: 0)
            ]
        )
        #expect(unrelatedCatalogChange.entries[0].inferredRegionID == "broad")

        let refreshed = updatedGeoJSONRemoteCache(
            existing: initial,
            summaries: [summary("one")],
            candidates: [candidate("specific", north: -34.8, east: 149.4, south: -35.2, west: 149)]
        )
        #expect(refreshed.entries[0].inferredRegionID == "specific")

        let moved = GeoJSONPrivateDocumentListItem(
            documentID: "one",
            name: "Plan one",
            version: 1,
            sizeBytes: 1,
            publishedSlug: nil,
            centroid: GeoJSONCoordinate(longitude: 151, latitude: -35)
        )
        let unresolved = updatedGeoJSONRemoteCache(
            existing: refreshed,
            summaries: [moved],
            candidates: [candidate("specific", north: -34.8, east: 149.4, south: -35.2, west: 149)]
        )
        #expect(unresolved.entries[0].inferredRegionID == nil)
        #expect(unresolved.entries[0].isRegionUnmatched)
    }

    private func summary(_ id: String) -> GeoJSONPrivateDocumentListItem {
        GeoJSONPrivateDocumentListItem(
            documentID: id,
            name: "Plan \(id)",
            version: 1,
            sizeBytes: 1,
            publishedSlug: nil,
            bbox: GeoJSONBoundingBox(minLongitude: 149, minLatitude: -35.2, maxLongitude: 149.2, maxLatitude: -35),
            centroid: GeoJSONCoordinate(longitude: 149.1, latitude: -35.1)
        )
    }

    private func candidate(_ id: String, north: Double, east: Double, south: Double, west: Double) -> MapRegionBoundsCandidate {
        MapRegionBoundsCandidate(regionID: id, bounds: RegionBounds(north: north, east: east, south: south, west: west))
    }
}
