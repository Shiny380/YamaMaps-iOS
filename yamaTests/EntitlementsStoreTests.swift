import Foundation
import Testing
@testable import yama

@MainActor
struct EntitlementsStoreTests {
    @Test func refreshLoadsCurrentEntitlementsAndTimestamp() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(
                isPro: true,
                expiresAt: Date(timeIntervalSince1970: 1_000),
                productID: "pro"
            )
        )
        let expectedTimestamp = Date(timeIntervalSince1970: 999)
        let repository = makeEntitlementsRepository(
            transport: client,
            now: { expectedTimestamp }
        )
        let store = EntitlementsStore(
            repository: repository,
            refreshInterval: 300,
            now: { expectedTimestamp }
        )

        await store.refresh()

        #expect(store.current == UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 1_000),
            productID: "pro"
        ))
        #expect(store.lastFetchedAt == expectedTimestamp)
        #expect(store.lastErrorMessage == nil)
        #expect(client.fetchCallCount == 1)
    }

    @Test func applyVerifiedExpiredProNormalizesToFree() {
        let now = Date(timeIntervalSince1970: 1_000)
        let store = EntitlementsStore(
            repository: makeEntitlementsRepository(transport: StubEntitlementsHTTPTransport()),
            now: { now }
        )

        store.applyVerifiedEntitlements(
            UserEntitlements(isPro: true, expiresAt: now, productID: "pro")
        )

        #expect(store.current == .free)
    }

    @Test func refreshIfNeededSkipsFreshSnapshotAndRefreshesAfterInterval() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
        )
        let repository = makeEntitlementsRepository(transport: client)
        var currentTime = Date(timeIntervalSince1970: 100)
        let store = EntitlementsStore(
            repository: repository,
            refreshInterval: 300,
            now: { currentTime }
        )

        await store.refreshIfNeeded()
        await store.refreshIfNeeded()
        #expect(client.fetchCallCount == 1)

        currentTime = Date(timeIntervalSince1970: 500)
        await store.refreshIfNeeded()
        #expect(client.fetchCallCount == 2)
    }

    @Test func initializesFromValidCachedProEntitlement() {
        let now = Date(timeIntervalSince1970: 1_000)
        let cacheStore = EntitlementsCacheStore(storage: EntitlementsStoreCacheStub())
        let cachedPro = UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 1_001),
            productID: "pro"
        )
        try? cacheStore.save(cachedPro, userID: "user-1")

        let store = EntitlementsStore(
            repository: makeEntitlementsRepository(transport: StubEntitlementsHTTPTransport()),
            userID: "user-1",
            cacheStore: cacheStore,
            now: { now }
        )

        #expect(store.current == cachedPro)
        #expect(store.lastFetchedAt == nil)
    }

    @Test func refreshCachesSuccessfulBackendResponse() async {
        let now = Date(timeIntervalSince1970: 1_000)
        let cacheStore = EntitlementsCacheStore(storage: EntitlementsStoreCacheStub())
        let expected = UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 1_001),
            productID: "pro"
        )
        let store = EntitlementsStore(
            repository: makeEntitlementsRepository(
                transport: StubEntitlementsHTTPTransport(
                    entitlements: EntitlementsResponse(
                        isPro: expected.isPro,
                        expiresAt: expected.expiresAt,
                        productID: expected.productID
                    )
                )
            ),
            userID: "user-1",
            cacheStore: cacheStore,
            now: { now }
        )

        await store.refresh()

        #expect(cacheStore.load(userID: "user-1", now: now) == expected)
    }

    @Test func concurrentRefreshesShareSingleInFlightRequest() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(
                isPro: true,
                expiresAt: Date(timeIntervalSince1970: 2_000_000_000),
                productID: "pro"
            )
        )
        client.responseDelayNanoseconds = 100_000_000
        let store = EntitlementsStore(repository: makeEntitlementsRepository(transport: client))

        let firstRefresh = Task { await store.refresh() }
        await waitForFetch(client)
        let secondRefresh = Task { await store.refresh() }

        #expect(store.isLoading)
        _ = await firstRefresh.value
        _ = await secondRefresh.value

        #expect(client.fetchCallCount == 1)
        #expect(store.current.hasActivePro)
        #expect(store.isLoading == false)
    }

    @Test func clearIgnoresCancelledInFlightRefresh() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(isPro: true, expiresAt: nil, productID: "pro")
        )
        client.responseDelayNanoseconds = 100_000_000
        let store = EntitlementsStore(repository: makeEntitlementsRepository(transport: client))

        let refresh = Task { await store.refresh() }
        await waitForFetch(client)
        store.clear()
        _ = await refresh.value

        #expect(store.current == .free)
        #expect(store.isLoading == false)
        #expect(store.lastFetchedAt == nil)
    }

    @Test func clearResetsStateToFree() async {
        let store = EntitlementsStore(
            repository: makeEntitlementsRepository(
                transport: StubEntitlementsHTTPTransport(
                    entitlements: EntitlementsResponse(isPro: true, expiresAt: nil, productID: "pro")
                )
            )
        )

        await store.refresh()
        store.clear()

        #expect(store.current == .free)
        #expect(store.lastFetchedAt == nil)
        #expect(store.lastErrorMessage == nil)
        #expect(store.isLoading == false)
    }

    private func waitForFetch(
        _ client: StubEntitlementsHTTPTransport,
        attempts: Int = 20
    ) async {
        for _ in 0..<attempts where client.fetchCallCount == 0 {
            await Task.yield()
        }
    }
}

private final class EntitlementsStoreCacheStub: EntitlementsCacheKeyValueStoring {
    private var values: [String: String] = [:]

    func string(forKey key: String) -> String? {
        values[key]
    }

    func set(_ value: String?, forKey key: String) {
        values[key] = value
    }
}
