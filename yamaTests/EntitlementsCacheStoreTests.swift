import Foundation
import Testing
@testable import yama

struct EntitlementsCacheStoreTests {
    private let now = Date(timeIntervalSince1970: 1_000)

    @Test func validProEntitlementLoadsForSameUserOffline() throws {
        let storage = EntitlementsCacheStoreStub()
        let store = EntitlementsCacheStore(storage: storage)
        let pro = UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 1_001),
            productID: "pro"
        )

        try store.save(pro, userID: "user-1")

        #expect(store.load(userID: "user-1", now: now) == pro)
    }

    @Test func expiredProEntitlementLoadsAsFreeOffline() throws {
        let store = EntitlementsCacheStore(storage: EntitlementsCacheStoreStub())
        try store.save(
            UserEntitlements(
                isPro: true,
                expiresAt: Date(timeIntervalSince1970: 999),
                productID: "pro"
            ),
            userID: "user-1"
        )

        #expect(store.load(userID: "user-1", now: now) == .free)
    }

    @Test func proEntitlementWithoutExpiryLoadsAsFreeOffline() throws {
        let store = EntitlementsCacheStore(storage: EntitlementsCacheStoreStub())
        try store.save(
            UserEntitlements(isPro: true, expiresAt: nil, productID: "pro"),
            userID: "user-1"
        )

        #expect(store.load(userID: "user-1", now: now) == .free)
    }

    @Test func cacheIsIsolatedPerUser() throws {
        let store = EntitlementsCacheStore(storage: EntitlementsCacheStoreStub())
        let pro = UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 1_001),
            productID: "pro"
        )
        try store.save(pro, userID: "user-1")

        #expect(store.load(userID: "user-2", now: now) == .free)
        #expect(store.load(userID: "user-1", now: now) == pro)
    }

    @Test func freeResponseReplacesCachedPro() throws {
        let store = EntitlementsCacheStore(storage: EntitlementsCacheStoreStub())
        let pro = UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 1_001),
            productID: "pro"
        )
        try store.save(pro, userID: "user-1")
        try store.save(.free, userID: "user-1")

        #expect(store.load(userID: "user-1", now: now) == .free)
    }

    @Test func removeDeletesOnlyRequestedUserCache() throws {
        let store = EntitlementsCacheStore(storage: EntitlementsCacheStoreStub())
        let pro = UserEntitlements(isPro: true, expiresAt: Date(timeIntervalSince1970: 1_001), productID: "pro")
        try store.save(pro, userID: "user-1")
        try store.save(pro, userID: "user-2")

        try store.remove(userID: "user-1")

        #expect(store.load(userID: "user-1", now: now) == .free)
        #expect(store.load(userID: "user-2", now: now) == pro)
    }

    @Test func malformedCacheLoadsAsFree() {
        let storage = EntitlementsCacheStoreStub()
        storage.values["entitlement_cache_snapshots_v1"] = "not-json"
        let store = EntitlementsCacheStore(storage: storage)

        #expect(store.load(userID: "user-1", now: now) == .free)
    }
}

private final class EntitlementsCacheStoreStub: EntitlementsCacheKeyValueStoring {
    var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }
}
