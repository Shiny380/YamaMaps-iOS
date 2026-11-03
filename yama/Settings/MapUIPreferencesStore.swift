import Foundation

protocol MapUIPreferencesKeyValueStoring {
    func string(forKey defaultName: String) -> String?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

extension UserDefaults: MapUIPreferencesKeyValueStoring {}

struct MapUIPreferencesStore {
    static let regionNameModeKey = "region_name_mode"
    static let regionShowFlagsKey = "region_show_flags"
    static let mapLabelDisplayModeKey = "map_label_display_mode"

    private enum Keys {
        static let actionDockPosition = "action_dock_position"
        static let activeColorPreset = "active_color_preset"
        static let automaticActivitySync = "automatic_activity_sync"
        static let pinnedOnlineRegions = "pinned_online_regions"
    }

    private let storage: any MapUIPreferencesKeyValueStoring

    init(storage: (any MapUIPreferencesKeyValueStoring)? = nil) {
        self.storage = storage ?? Self.defaultStorage
    }

    private static var defaultStorage: any MapUIPreferencesKeyValueStoring {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil,
              let testStorage = UserDefaults(suiteName: "com.dmcdev.yama.test-preferences") else {
            return UserDefaults.standard
        }
        return testStorage
    }

    func storedActionDockSide() -> MapActionDockSide? {
        guard let rawValue = storage.string(forKey: Keys.actionDockPosition) else {
            return nil
        }
        return MapActionDockSide(rawValue: rawValue)
    }

    func saveActionDockSide(_ actionDockSide: MapActionDockSide) {
        if actionDockSide == .bottomRight {
            storage.removeObject(forKey: Keys.actionDockPosition)
        } else {
            storage.set(actionDockSide.rawValue, forKey: Keys.actionDockPosition)
        }
    }

    func storedActiveColorPreset() -> ActiveColorPreset? {
        guard let rawValue = storage.string(forKey: Keys.activeColorPreset) else {
            return nil
        }
        return ActiveColorPreset(rawValue: rawValue)
    }

    func saveActiveColorPreset(_ activeColorPreset: ActiveColorPreset) {
        if activeColorPreset == .teal {
            storage.removeObject(forKey: Keys.activeColorPreset)
        } else {
            storage.set(activeColorPreset.rawValue, forKey: Keys.activeColorPreset)
        }
    }

    func storedMapLabelDisplayMode() -> MapLabelDisplayMode {
        MapLabelDisplayMode(rawValue: storage.string(forKey: Self.mapLabelDisplayModeKey) ?? "")
            ?? .nativeEnglish
    }

    func saveMapLabelDisplayMode(_ mode: MapLabelDisplayMode) {
        storage.set(mode.rawValue, forKey: Self.mapLabelDisplayModeKey)
    }

    func storedPinnedOnlineRegions() -> [PinnedOnlineRegion] {
        guard let raw = storage.string(forKey: Keys.pinnedOnlineRegions),
              let data = raw.data(using: .utf8),
              let pins = try? JSONDecoder().decode([PinnedOnlineRegion].self, from: data) else {
            return []
        }
        return distinctOnlineRegionPins(pins)
    }

    func savePinnedOnlineRegions(_ pins: [PinnedOnlineRegion]) {
        guard !pins.isEmpty else {
            storage.removeObject(forKey: Keys.pinnedOnlineRegions)
            return
        }
        guard let data = try? JSONEncoder().encode(pins) else { return }
        storage.set(String(decoding: data, as: UTF8.self), forKey: Keys.pinnedOnlineRegions)
    }

    func storedAutomaticActivitySync() -> Bool {
        storage.string(forKey: Keys.automaticActivitySync) == "true"
    }

    func saveAutomaticActivitySync(_ enabled: Bool) {
        if enabled {
            storage.set("true", forKey: Keys.automaticActivitySync)
        } else {
            storage.removeObject(forKey: Keys.automaticActivitySync)
        }
    }
}
