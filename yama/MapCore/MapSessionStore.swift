import Foundation

struct MapSessionSnapshot: Equatable, Sendable, Codable {
    let selectedTarget: SelectedMapTarget?
    let selectedMainMenuTab: MainMenuTab?
    let mapReturnTab: MainMenuTab?
    let selectedRegionsTab: RegionsTab?
    let lastMapOpenKey: String?
    let lastViewedCamera: SavedMapCamera?
    let savedCamerasByMapKey: [String: SavedMapCamera]
    let savedLayerOverridesByKey: [String: [String: LayerGroupOverride]]
    let savedAllowLayeringByKey: [String: Bool]
    let preferredOnlineStyleIDsByRegion: [String: String]
    let actionDockSide: MapActionDockSide?

    init(
        selectedTarget: SelectedMapTarget? = nil,
        selectedMainMenuTab: MainMenuTab? = nil,
        mapReturnTab: MainMenuTab? = nil,
        selectedRegionsTab: RegionsTab? = nil,
        lastMapOpenKey: String? = nil,
        lastViewedCamera: SavedMapCamera? = nil,
        savedCamerasByMapKey: [String: SavedMapCamera] = [:],
        savedLayerOverridesByKey: [String: [String: LayerGroupOverride]] = [:],
        savedAllowLayeringByKey: [String: Bool] = [:],
        preferredOnlineStyleIDsByRegion: [String: String] = [:],
        actionDockSide: MapActionDockSide? = nil
    ) {
        self.selectedTarget = selectedTarget
        self.selectedMainMenuTab = selectedMainMenuTab
        self.mapReturnTab = mapReturnTab
        self.selectedRegionsTab = selectedRegionsTab
        self.lastMapOpenKey = lastMapOpenKey?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        self.lastViewedCamera = lastViewedCamera
        self.savedCamerasByMapKey = savedCamerasByMapKey
        self.savedLayerOverridesByKey = savedLayerOverridesByKey
        self.savedAllowLayeringByKey = savedAllowLayeringByKey
        self.preferredOnlineStyleIDsByRegion = preferredOnlineStyleIDsByRegion
        self.actionDockSide = actionDockSide
    }

    var isEmpty: Bool {
        selectedTarget == nil &&
        selectedMainMenuTab == nil &&
        mapReturnTab == nil &&
        selectedRegionsTab == nil &&
        lastMapOpenKey == nil &&
        lastViewedCamera == nil &&
        savedCamerasByMapKey.isEmpty &&
        savedLayerOverridesByKey.isEmpty &&
        savedAllowLayeringByKey.isEmpty &&
        preferredOnlineStyleIDsByRegion.isEmpty &&
        actionDockSide == nil
    }
}

protocol MapSessionStoring {
    func loadSnapshot() throws -> MapSessionSnapshot?
    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws
}

protocol MapSessionKeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

extension UserDefaults: MapSessionKeyValueStoring {}

struct MapSessionStore: MapSessionStoring {
    private enum Keys {
        static let snapshotJSON = "map_session_snapshot_json"
    }

    private let storage: any MapSessionKeyValueStoring
    private let snapshotKey: String
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        userID: String,
        storage: any MapSessionKeyValueStoring = UserDefaults.standard,
        encoder: JSONEncoder = JSONEncoder(),
        decoder: JSONDecoder = JSONDecoder()
    ) {
        // Keep each account's map selection, cameras and overrides isolated.
        // Legacy unscoped snapshots cannot be assigned to an account safely.
        self.snapshotKey = "\(Keys.snapshotJSON).\(userID)"
        self.storage = storage
        self.encoder = encoder
        self.decoder = decoder
    }

    func loadSnapshot() throws -> MapSessionSnapshot? {
        guard let rawSnapshot = storage.string(forKey: snapshotKey), !rawSnapshot.isEmpty else {
            return nil
        }

        guard let data = rawSnapshot.data(using: .utf8) else {
            return nil
        }

        return try? decoder.decode(MapSessionSnapshot.self, from: data)
    }

    func saveSnapshot(_ snapshot: MapSessionSnapshot?) throws {
        guard let snapshot, !snapshot.isEmpty else {
            storage.set(nil, forKey: snapshotKey)
            return
        }

        let data = try encoder.encode(snapshot)
        storage.set(String(decoding: data, as: UTF8.self), forKey: snapshotKey)
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
