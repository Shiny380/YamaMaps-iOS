import Foundation
import Testing
@testable import yama

@MainActor
struct MapSessionStoreTests {
    @Test func loadSnapshotReturnsNilWhenUnset() throws {
        let store = MapSessionStore(userID: "user-1", storage: InMemoryMapSessionStorage())

        #expect(try store.loadSnapshot() == nil)
    }

    @Test func saveAndLoadSnapshotRoundTripsSelectedTargetLastOpenKeyAndSavedCameras() throws {
        let storage = InMemoryMapSessionStorage()
        let store = MapSessionStore(userID: "user-1", storage: storage)
        let snapshot = MapSessionSnapshot(
            selectedTarget: .offline(
                try #require(
                    SelectedOfflineMapTarget(
                        offlineRegionID: "pack-42",
                        sourceRegionID: "alpine-region"
                    )
                )
            ),
            selectedMainMenuTab: .library,
            mapReturnTab: .profile,
            selectedRegionsTab: .offline,
            lastMapOpenKey: " offline:pack-42 ",
            lastViewedCamera: SavedMapCamera(
                latitude: -35,
                longitude: 149,
                zoom: 7,
                bearing: 5,
                pitch: 10
            ),
            savedCamerasByMapKey: [
                "offline:pack-42": SavedMapCamera(
                    latitude: -36.4560494,
                    longitude: 148.2636783,
                    zoom: 9,
                    bearing: 12,
                    pitch: 45
                )
            ],
            savedLayerOverridesByKey: [
                "offline:pack-42|terrain": [
                    "roads": LayerGroupOverride(visible: false, opacity: 0.4)
                ]
            ],
            savedAllowLayeringByKey: [
                "offline:pack-42|terrain": true
            ],
            preferredOnlineStyleIDsByRegion: [
                "region-1": "terrain",
                "region-2": "satellite"
            ],
            actionDockSide: .bottomLeft
        )

        try store.saveSnapshot(snapshot)
        let loaded = try #require(try store.loadSnapshot())

        #expect(loaded.selectedTarget == snapshot.selectedTarget)
        #expect(loaded.selectedMainMenuTab == .library)
        #expect(loaded.mapReturnTab == .profile)
        #expect(loaded.selectedRegionsTab == .offline)
        #expect(loaded.lastMapOpenKey == "offline:pack-42")
        #expect(loaded.lastViewedCamera == snapshot.lastViewedCamera)
        #expect(loaded.savedCamerasByMapKey == snapshot.savedCamerasByMapKey)
        #expect(loaded.savedLayerOverridesByKey == snapshot.savedLayerOverridesByKey)
        #expect(loaded.savedAllowLayeringByKey == snapshot.savedAllowLayeringByKey)
        #expect(loaded.preferredOnlineStyleIDsByRegion == snapshot.preferredOnlineStyleIDsByRegion)
        #expect(loaded.actionDockSide == .bottomLeft)
    }

    @Test func saveAndLoadSnapshotRoundTripsSelectedRegionsTabOnly() throws {
        let storage = InMemoryMapSessionStorage()
        let store = MapSessionStore(userID: "user-1", storage: storage)
        let snapshot = MapSessionSnapshot(selectedRegionsTab: .offline)

        try store.saveSnapshot(snapshot)
        let loaded = try #require(try store.loadSnapshot())

        #expect(loaded.selectedMainMenuTab == nil)
        #expect(loaded.mapReturnTab == nil)
        #expect(loaded.selectedRegionsTab == .offline)
    }

    @Test func saveAndLoadSnapshotRoundTripsMainMenuStateIndividually() throws {
        let storage = InMemoryMapSessionStorage()
        let store = MapSessionStore(userID: "user-1", storage: storage)
        let snapshot = MapSessionSnapshot(
            selectedMainMenuTab: .community,
            mapReturnTab: .profile,
            selectedRegionsTab: .offline
        )

        try store.saveSnapshot(snapshot)
        let loaded = try #require(try store.loadSnapshot())

        #expect(loaded.selectedMainMenuTab == .community)
        #expect(loaded.mapReturnTab == .profile)
        #expect(loaded.selectedRegionsTab == .offline)
    }

    @Test func saveAndLoadSnapshotRoundTripsPreferredOnlineStyleIDs() throws {
        let storage = InMemoryMapSessionStorage()
        let store = MapSessionStore(userID: "user-1", storage: storage)
        let snapshot = MapSessionSnapshot(
            preferredOnlineStyleIDsByRegion: [
                "region-1": "outdoors",
                "region-2": "terrain"
            ]
        )

        try store.saveSnapshot(snapshot)
        let loaded = try #require(try store.loadSnapshot())

        #expect(loaded.preferredOnlineStyleIDsByRegion == ["region-1": "outdoors", "region-2": "terrain"])
    }

    @Test func saveSnapshotClearsStorageWhenSnapshotIsNil() throws {
        let storage = InMemoryMapSessionStorage()
        let store = MapSessionStore(userID: "user-1", storage: storage)

        try store.saveSnapshot(MapSessionSnapshot(lastMapOpenKey: "online:region-1"))
        try store.saveSnapshot(nil)

        #expect(storage.values["map_session_snapshot_json.user-1"] == nil)
        #expect(try store.loadSnapshot() == nil)
    }

    @Test func saveSnapshotClearsStorageWhenSnapshotIsEmpty() throws {
        let storage = InMemoryMapSessionStorage()
        let store = MapSessionStore(userID: "user-1", storage: storage)

        try store.saveSnapshot(MapSessionSnapshot())

        #expect(storage.values["map_session_snapshot_json.user-1"] == nil)
    }

    @Test func loadSnapshotReturnsNilForInvalidJSON() throws {
        let storage = InMemoryMapSessionStorage()
        storage.values["map_session_snapshot_json.user-1"] = "{not-json}"
        let store = MapSessionStore(userID: "user-1", storage: storage)

        #expect(try store.loadSnapshot() == nil)
    }

    @Test func mapSessionsAreIsolatedAcrossAccounts() throws {
        let storage = InMemoryMapSessionStorage()
        let first = MapSessionStore(userID: "user-1", storage: storage)
        let second = MapSessionStore(userID: "user-2", storage: storage)
        let firstSnapshot = MapSessionSnapshot(lastMapOpenKey: "offline:first")
        let secondSnapshot = MapSessionSnapshot(lastMapOpenKey: "offline:second")

        try first.saveSnapshot(firstSnapshot)
        #expect(try second.loadSnapshot() == nil)

        try second.saveSnapshot(secondSnapshot)
        #expect(try first.loadSnapshot() == firstSnapshot)
        #expect(try second.loadSnapshot() == secondSnapshot)

        try second.saveSnapshot(nil)
        #expect(try first.loadSnapshot() == firstSnapshot)
        #expect(try second.loadSnapshot() == nil)
    }

    @Test func unscopedLegacySnapshotIsNeverRestoredForAnotherUser() throws {
        let storage = InMemoryMapSessionStorage()
        let legacySnapshot = MapSessionSnapshot(lastMapOpenKey: "offline:previous-account")
        let legacyData = try JSONEncoder().encode(legacySnapshot)
        storage.values["map_session_snapshot_json"] = String(decoding: legacyData, as: UTF8.self)

        let newStore = MapSessionStore(userID: "user-2", storage: storage)
        #expect(try newStore.loadSnapshot() == nil)
    }
}

final class InMemoryMapSessionStorage: MapSessionKeyValueStoring {
    var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }
}
