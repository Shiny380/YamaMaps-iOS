import Foundation
import Testing
@testable import yama

@MainActor
struct AvailableRegionsStoreTests {

    @Test func hashPayloadIsStableForIdenticalPayloads() {
        let payload = "{\"provider-a\":{\"name\":\"Provider A\",\"nav_regions\":[]}}"

        #expect(BaseMapStylesStore.hashPayload(payload) == BaseMapStylesStore.hashPayload(payload))
    }

    @Test func hashPayloadChangesWhenPayloadChanges() {
        let first = BaseMapStylesStore.hashPayload("{\"provider-a\":{\"name\":\"Provider A\",\"nav_regions\":[]}}")
        let second = BaseMapStylesStore.hashPayload("{\"provider-b\":{\"name\":\"Provider B\",\"nav_regions\":[]}}")

        #expect(first != second)
    }

    @Test func loadSnapshotFallsBackToHashOfRawJSON() throws {
        let storage = InMemoryAvailableRegionsCacheStorage()
        storage.values["available_regions_json"] = "{\"provider-a\":{\"name\":\"Provider A\",\"nav_regions\":[]}}"
        let store = AvailableRegionsStore(storage: storage)

        let snapshot = try #require(try store.loadSnapshot())

        #expect(snapshot.contentHash == BaseMapStylesStore.hashPayload(snapshot.rawJSON))
        #expect(snapshot.updatedAtEpochMs == 0)
    }
}

final class InMemoryAvailableRegionsCacheStorage: AvailableRegionsCacheKeyValueStoring {
    var values: [String: Any] = [:]

    func string(forKey key: String) -> String? {
        values[key] as? String
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }

    func object(forKey key: String) -> Any? {
        values[key]
    }
}
