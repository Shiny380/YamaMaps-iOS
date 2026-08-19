import Foundation

struct EntitlementCacheSnapshot: Codable, Equatable, Sendable {
    let entitlements: UserEntitlements
    let fetchedAt: Date
}

protocol EntitlementsCacheKeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

extension UserDefaults: EntitlementsCacheKeyValueStoring {}

struct EntitlementsCacheStore {
    private enum Keys {
        static let snapshotsJSON = "entitlement_cache_snapshots_v1"
    }

    private let storage: any EntitlementsCacheKeyValueStoring
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        storage: any EntitlementsCacheKeyValueStoring = UserDefaults.standard,
        encoder: JSONEncoder = JSONEncoder(),
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.storage = storage
        self.encoder = encoder
        self.decoder = decoder
    }

    func load(userID: String, now: Date) -> UserEntitlements {
        guard let snapshot = loadSnapshots()[normalizedUserID(userID)],
              snapshot.entitlements.isPro,
              let expiresAt = snapshot.entitlements.expiresAt,
              expiresAt > now else {
            return .free
        }
        return snapshot.entitlements
    }

    func save(_ entitlements: UserEntitlements, userID: String, fetchedAt: Date) throws {
        var snapshots = loadSnapshots()
        snapshots[normalizedUserID(userID)] = EntitlementCacheSnapshot(
            entitlements: entitlements,
            fetchedAt: fetchedAt
        )
        try saveSnapshots(snapshots)
    }

    func remove(userID: String) throws {
        var snapshots = loadSnapshots()
        snapshots.removeValue(forKey: normalizedUserID(userID))
        try saveSnapshots(snapshots)
    }

    func keyName() -> String {
        Keys.snapshotsJSON
    }

    private func normalizedUserID(_ userID: String) -> String {
        userID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func loadSnapshots() -> [String: EntitlementCacheSnapshot] {
        guard let rawSnapshots = storage.string(forKey: Keys.snapshotsJSON),
              let data = rawSnapshots.data(using: .utf8),
              let snapshots = try? decoder.decode([String: EntitlementCacheSnapshot].self, from: data) else {
            return [:]
        }
        return snapshots
    }

    private func saveSnapshots(_ snapshots: [String: EntitlementCacheSnapshot]) throws {
        guard !snapshots.isEmpty else {
            storage.set(nil, forKey: Keys.snapshotsJSON)
            return
        }
        let data = try encoder.encode(snapshots)
        storage.set(String(decoding: data, as: UTF8.self), forKey: Keys.snapshotsJSON)
    }
}
