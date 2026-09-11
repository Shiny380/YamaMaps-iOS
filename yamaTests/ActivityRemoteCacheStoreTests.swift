import Foundation
import Testing
@testable import yama

struct ActivityRemoteCacheStoreTests {
    @Test func roundTripsInferredRegionsIncludingUnresolvedEntries() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ActivityRemoteCacheStore(filesDirectoryURL: directory)
        let cache = ActivityRemoteCache(
            inferenceContextKey: "regions-v1",
            entries: [
                ActivityRemoteCacheEntry(summary: summary("one"), geometryKey: "geometry-one", inferredRegionID: "region-1"),
                ActivityRemoteCacheEntry(summary: summary("two"), geometryKey: "geometry-two", inferredRegionID: nil)
            ]
        )

        try store.save(cache, userID: "user-1")
        #expect(try store.load(userID: "user-1") == cache)
    }

    @Test func migratesLegacySummaryArrayWithoutInferredRegions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let userID = "user-1"
        let hash = ActivitySyncStore().contentHash(Data(userID.utf8))
        let url = directory.appendingPathComponent("activity-sync/remote-\(hash).json")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([summary("one")]).write(to: url)

        let cache = try ActivityRemoteCacheStore(filesDirectoryURL: directory).load(userID: userID)
        #expect(cache.inferenceContextKey.isEmpty)
        #expect(cache.entries[0].inferredRegionID == nil)
        #expect(cache.entries[0].geometryKey == activitySummaryGeometryKey(summary("one")))
    }

    private func summary(_ id: String) -> ActivityCloudSummary {
        ActivityCloudSummary(
            activityID: id,
            name: "Activity \(id)",
            version: 1,
            sizeBytes: 1,
            createdAt: "2026-01-01T00:00:00Z",
            updatedAt: "2026-01-01T00:00:00Z"
        )
    }
}
