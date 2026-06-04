import Foundation

struct BaseMapStylesCacheSnapshot: Equatable, Sendable {
    let rawJSON: String
    let contentHash: String
    let updatedAtEpochMs: Int64
}

protocol BaseMapStylesCacheStoring {
    func loadSnapshot() throws -> BaseMapStylesCacheSnapshot?
    func saveSnapshot(_ snapshot: BaseMapStylesCacheSnapshot) throws
}

protocol BaseMapStylesCacheKeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
    func object(forKey key: String) -> Any?
}

extension UserDefaults: BaseMapStylesCacheKeyValueStoring {}

struct BaseMapStylesStore: BaseMapStylesCacheStoring {
    private enum Keys {
        static let rawJSON = "base_map_styles_json"
        static let contentHash = "base_map_styles_hash"
        static let updatedAtEpochMs = "base_map_styles_updated_at_ms"
    }

    private let storage: any BaseMapStylesCacheKeyValueStoring

    init(storage: any BaseMapStylesCacheKeyValueStoring = UserDefaults.standard) {
        self.storage = storage
    }

    func loadSnapshot() throws -> BaseMapStylesCacheSnapshot? {
        guard let rawJSON = storage.string(forKey: Keys.rawJSON) else {
            return nil
        }

        let contentHash = storage.string(forKey: Keys.contentHash) ?? Self.hashPayload(rawJSON)
        let updatedAtEpochMs = NetworkCacheSupport.readUpdatedAtEpochMs(
            from: storage,
            key: Keys.updatedAtEpochMs
        )
        return BaseMapStylesCacheSnapshot(
            rawJSON: rawJSON,
            contentHash: contentHash,
            updatedAtEpochMs: updatedAtEpochMs
        )
    }

    func saveSnapshot(_ snapshot: BaseMapStylesCacheSnapshot) throws {
        storage.set(snapshot.rawJSON, forKey: Keys.rawJSON)
        storage.set(snapshot.contentHash, forKey: Keys.contentHash)
        storage.set(String(snapshot.updatedAtEpochMs), forKey: Keys.updatedAtEpochMs)
    }

    static func parseStyles(rawJSON: String) -> [MapStyle]? {
        guard let data = rawJSON.data(using: .utf8),
              let jsonArray = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            return nil
        }

        var styles: [MapStyle] = []
        styles.reserveCapacity(jsonArray.count)

        for item in jsonArray {
            guard let id = item["id"] as? String,
                  let name = item["name"] as? String else {
                return nil
            }
            styles.append(MapStyle(id: id, label: name))
        }

        return styles
    }

    static func hashPayload(_ rawJSON: String) -> String {
        NetworkCacheSupport.hashPayload(rawJSON)
    }
}
