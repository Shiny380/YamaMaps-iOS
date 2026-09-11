import Foundation

protocol MapUIPreferencesKeyValueStoring {
    func string(forKey defaultName: String) -> String?
    func set(_ value: Any?, forKey defaultName: String)
    func removeObject(forKey defaultName: String)
}

extension UserDefaults: MapUIPreferencesKeyValueStoring {}

struct MapUIPreferencesStore {
    private enum Keys {
        static let actionDockPosition = "action_dock_position"
        static let activeColorPreset = "active_color_preset"
        static let automaticActivitySync = "automatic_activity_sync"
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
