import Foundation

struct AvailableRegionsCacheSnapshot: Equatable, Sendable {
    let rawJSON: String
    let contentHash: String
    let updatedAtEpochMs: Int64
}

protocol AvailableRegionsCacheStoring {
    func loadSnapshot() throws -> AvailableRegionsCacheSnapshot?
    func saveSnapshot(_ snapshot: AvailableRegionsCacheSnapshot) throws
}

protocol AvailableRegionsCacheKeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
    func object(forKey key: String) -> Any?
}

extension UserDefaults: AvailableRegionsCacheKeyValueStoring {}

struct AvailableRegionsStore: AvailableRegionsCacheStoring {
    private enum Keys {
        static let rawJSON = "available_regions_json"
        static let contentHash = "available_regions_hash"
        static let updatedAtEpochMs = "available_regions_updated_at_ms"
    }

    private let storage: any AvailableRegionsCacheKeyValueStoring

    init(storage: any AvailableRegionsCacheKeyValueStoring = UserDefaults.standard) {
        self.storage = storage
    }

    func loadSnapshot() throws -> AvailableRegionsCacheSnapshot? {
        guard let rawJSON = storage.string(forKey: Keys.rawJSON) else {
            return nil
        }

        let contentHash = storage.string(forKey: Keys.contentHash) ?? NetworkCacheSupport.hashPayload(rawJSON)
        let updatedAtEpochMs = NetworkCacheSupport.readUpdatedAtEpochMs(
            from: storage,
            key: Keys.updatedAtEpochMs
        )

        return AvailableRegionsCacheSnapshot(
            rawJSON: rawJSON,
            contentHash: contentHash,
            updatedAtEpochMs: updatedAtEpochMs
        )
    }

    func saveSnapshot(_ snapshot: AvailableRegionsCacheSnapshot) throws {
        storage.set(snapshot.rawJSON, forKey: Keys.rawJSON)
        storage.set(snapshot.contentHash, forKey: Keys.contentHash)
        storage.set(String(snapshot.updatedAtEpochMs), forKey: Keys.updatedAtEpochMs)
    }
}
