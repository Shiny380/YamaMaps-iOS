import Foundation
import Testing
@testable import yama

struct ProfileCacheStoreTests {
    @Test func cachePreservesProfileAndExplicitNoProfileStatePerUser() throws {
        let storage = ProfileCacheStoreStub()
        let store = ProfileCacheStore(storage: storage)
        let profile = UserProfile(
            id: "user-1",
            username: "dan",
            displayName: "Dan",
            avatarPath: "user-1/avatar.jpg",
            bio: "Bio",
            websiteURL: "example.com"
        )

        try store.saveProfile(profile, userID: "user-1")
        try store.saveNoProfile(userID: "user-2")

        #expect(store.load(userID: "user-1") == .profile(profile))
        #expect(store.load(userID: "user-2") == .noProfile)
        #expect(store.load(userID: "user-3") == .unknown)
    }

    @Test func removeClearsOnlyRequestedUsersSnapshot() throws {
        let storage = ProfileCacheStoreStub()
        let store = ProfileCacheStore(storage: storage)
        let profile = UserProfile(
            id: "user-1",
            username: "dan",
            displayName: nil,
            avatarPath: nil,
            bio: nil,
            websiteURL: nil
        )
        try store.saveProfile(profile, userID: "user-1")
        try store.saveNoProfile(userID: "user-2")

        try store.remove(userID: "user-1")

        #expect(store.load(userID: "user-1") == .unknown)
        #expect(store.load(userID: "user-2") == .noProfile)
    }

    @Test func malformedCacheLoadsAsUnknown() {
        let storage = ProfileCacheStoreStub()
        storage.values["profile_cache_snapshots_v1"] = "not-json"
        let store = ProfileCacheStore(storage: storage)

        #expect(store.load(userID: "user-1") == .unknown)
    }
}

private final class ProfileCacheStoreStub: ProfileCacheKeyValueStoring {
    var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }
}
