import Foundation
import Testing
@testable import yama

@MainActor
struct BaseMapStylesStoreTests {

    @Test func hashPayloadIsStableForIdenticalPayloads() {
        let payload = "[{\"id\":\"satellite\",\"name\":\"Satellite\"}]"

        #expect(BaseMapStylesStore.hashPayload(payload) == BaseMapStylesStore.hashPayload(payload))
    }

    @Test func hashPayloadChangesWhenPayloadChanges() {
        let first = BaseMapStylesStore.hashPayload("[{\"id\":\"satellite\",\"name\":\"Satellite\"}]")
        let second = BaseMapStylesStore.hashPayload("[{\"id\":\"terrain\",\"name\":\"Terrain\"}]")

        #expect(first != second)
    }

    @Test func loadSnapshotFallsBackToHashOfRawJSON() throws {
        let storage = InMemoryBaseMapStylesCacheStorage()
        storage.values["base_map_styles_json"] = "[{\"id\":\"satellite\",\"name\":\"Satellite\"}]"
        let store = BaseMapStylesStore(storage: storage)

        let snapshot = try #require(try store.loadSnapshot())

        #expect(snapshot.rawJSON == "[{\"id\":\"satellite\",\"name\":\"Satellite\"}]")
        #expect(snapshot.contentHash == BaseMapStylesStore.hashPayload(snapshot.rawJSON))
        #expect(snapshot.updatedAtEpochMs == 0)
    }

    @Test func parseStylesBuildsBaseStyleModels() {
        let styles = BaseMapStylesStore.parseStyles(
            rawJSON: #"[{"id":"satellite","name":"Satellite"},{"id":"terrain","name":"Terrain"}]"#
        )

        #expect(styles == [
            MapStyle(id: "satellite", label: "Satellite"),
            MapStyle(id: "terrain", label: "Terrain")
        ])
    }

    @Test func parseStylesRejectsEntriesMissingRequiredFields() {
        let styles = BaseMapStylesStore.parseStyles(
            rawJSON: #"[{"id":"satellite"}]"#
        )

        #expect(styles == nil)
    }
}

final class InMemoryBaseMapStylesCacheStorage: BaseMapStylesCacheKeyValueStoring {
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
