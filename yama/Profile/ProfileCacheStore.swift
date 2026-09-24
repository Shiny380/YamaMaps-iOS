import Foundation

enum CachedProfileState: Equatable, Sendable {
    case unknown
    case noProfile
    case profile(UserProfile)
}

private struct ProfileCacheSnapshot: Codable, Equatable, Sendable {
    let exists: Bool
    let profile: UserProfile?
}

protocol ProfileCacheKeyValueStoring {
    func string(forKey key: String) -> String?
    func set(_ value: String?, forKey key: String)
}

extension UserDefaults: ProfileCacheKeyValueStoring {}

struct ProfileCacheStore {
    private enum Keys {
        static let snapshotsJSON = "profile_cache_snapshots_v1"
    }

    private let storage: any ProfileCacheKeyValueStoring
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        storage: any ProfileCacheKeyValueStoring = UserDefaults.standard,
        encoder: JSONEncoder = JSONEncoder(),
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.storage = storage
        self.encoder = encoder
        self.decoder = decoder
    }

    func load(userID: String) -> CachedProfileState {
        guard let snapshot = loadSnapshots()[normalizedUserID(userID)] else {
            return .unknown
        }
        if snapshot.exists {
            guard let profile = snapshot.profile else {
                return .unknown
            }
            return .profile(profile)
        }
        return .noProfile
    }

    func saveProfile(_ profile: UserProfile, userID: String) throws {
        var snapshots = loadSnapshots()
        snapshots[normalizedUserID(userID)] = ProfileCacheSnapshot(
            exists: true,
            profile: profile
        )
        try saveSnapshots(snapshots)
    }

    func saveNoProfile(userID: String) throws {
        var snapshots = loadSnapshots()
        snapshots[normalizedUserID(userID)] = ProfileCacheSnapshot(
            exists: false,
            profile: nil
        )
        try saveSnapshots(snapshots)
    }

    func remove(userID: String) throws {
        var snapshots = loadSnapshots()
        snapshots.removeValue(forKey: normalizedUserID(userID))
        try saveSnapshots(snapshots)
    }

    private func normalizedUserID(_ userID: String) -> String {
        userID.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func loadSnapshots() -> [String: ProfileCacheSnapshot] {
        guard let raw = storage.string(forKey: Keys.snapshotsJSON),
              let data = raw.data(using: .utf8),
              let snapshots = try? decoder.decode(
                [String: ProfileCacheSnapshot].self,
                from: data
              ) else {
            return [:]
        }
        return snapshots
    }

    private func saveSnapshots(
        _ snapshots: [String: ProfileCacheSnapshot]
    ) throws {
        guard !snapshots.isEmpty else {
            storage.set(nil, forKey: Keys.snapshotsJSON)
            return
        }
        let data = try encoder.encode(snapshots)
        storage.set(String(decoding: data, as: UTF8.self), forKey: Keys.snapshotsJSON)
    }
}
