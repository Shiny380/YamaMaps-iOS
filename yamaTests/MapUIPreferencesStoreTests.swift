import Testing
@testable import yama

struct MapUIPreferencesStoreTests {
    @Test func labelDisplayModeDefaultsAndPersistence() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)
        #expect(store.storedMapLabelDisplayMode() == .nativeEnglish)

        for mode in MapLabelDisplayMode.allCases {
            store.saveMapLabelDisplayMode(mode)
            #expect(store.storedMapLabelDisplayMode() == mode)
            #expect(storage.values[MapUIPreferencesStore.mapLabelDisplayModeKey] == mode.rawValue)
        }

        storage.values[MapUIPreferencesStore.mapLabelDisplayModeKey] = "invalid"
        #expect(store.storedMapLabelDisplayMode() == .nativeEnglish)
    }

    @Test func missingDockSideDefaultsToNilStoredValue() {
        let store = MapUIPreferencesStore(storage: MapUIPreferencesStoreTestStorage())

        #expect(store.storedActionDockSide() == nil)
    }

    @Test func savingDockSideStoresNonDefaultRawValue() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)

        store.saveActionDockSide(.bottomLeft)

        #expect(store.storedActionDockSide() == .bottomLeft)
        #expect(storage.values["action_dock_position"] == MapActionDockSide.bottomLeft.rawValue)
    }

    @Test func savingDefaultDockSideClearsStoredValue() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)

        store.saveActionDockSide(.bottomLeft)
        store.saveActionDockSide(.bottomRight)

        #expect(store.storedActionDockSide() == nil)
        #expect(storage.values["action_dock_position"] == nil)
    }

    @Test func pinnedRegionsRoundTripAndCanBeCleared() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)
        let pins = [
            PinnedOnlineRegion(providerID: "jp", pathNames: ["Nagano"], regionID: ""),
            PinnedOnlineRegion(providerID: "jp", pathNames: ["Nagano", "Hakuba"], regionID: "hakuba")
        ]

        store.savePinnedOnlineRegions(pins)
        #expect(store.storedPinnedOnlineRegions() == pins)

        store.savePinnedOnlineRegions([])
        #expect(store.storedPinnedOnlineRegions().isEmpty)
        #expect(storage.values["pinned_online_regions"] == nil)
    }

    @Test func duplicatePinIdentitiesAreRemovedWhenLoading() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)
        let original = PinnedOnlineRegion(providerID: "jp", pathNames: ["Old", "Hakuba"], regionID: "hakuba")
        let moved = PinnedOnlineRegion(providerID: "jp", pathNames: ["New", "Hakuba"], regionID: "hakuba")
        let parent = PinnedOnlineRegion(providerID: "jp", pathNames: ["Nagano"], regionID: "")

        store.savePinnedOnlineRegions([original, moved, parent])
        #expect(store.storedPinnedOnlineRegions() == [original, parent])
    }

    @Test func malformedPinnedRegionPreferencesDoNotCrash() {
        let storage = MapUIPreferencesStoreTestStorage()
        storage.values["pinned_online_regions"] = "{invalid"
        #expect(MapUIPreferencesStore(storage: storage).storedPinnedOnlineRegions().isEmpty)
    }

    @Test func savingActiveColorStoresNonDefaultRawValue() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)

        store.saveActiveColorPreset(.red)

        #expect(store.storedActiveColorPreset() == .red)
        #expect(storage.values["active_color_preset"] == ActiveColorPreset.red.rawValue)
    }

    @Test func savingDefaultActiveColorClearsStoredValue() {
        let storage = MapUIPreferencesStoreTestStorage()
        let store = MapUIPreferencesStore(storage: storage)

        store.saveActiveColorPreset(.red)
        store.saveActiveColorPreset(.teal)

        #expect(store.storedActiveColorPreset() == nil)
        #expect(storage.values["active_color_preset"] == nil)
    }
}

private final class MapUIPreferencesStoreTestStorage: MapUIPreferencesKeyValueStoring {
    var values: [String: String] = [:]

    func string(forKey defaultName: String) -> String? {
        values[defaultName]
    }

    func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value as? String
    }

    func removeObject(forKey defaultName: String) {
        values.removeValue(forKey: defaultName)
    }
}
