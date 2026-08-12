import Foundation
import Testing
@testable import yama

@MainActor
struct EntitlementsStoreTests {
    @Test func refreshLoadsCurrentEntitlementsAndTimestamp() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(
                isPro: true,
                expiresAt: Date(timeIntervalSince1970: 456),
                productID: "pro"
            )
        )
        let repository = makeEntitlementsRepository(transport: client)
        let expectedTimestamp = Date(timeIntervalSince1970: 999)
        let store = EntitlementsStore(
            repository: repository,
            refreshInterval: 300,
            now: { expectedTimestamp }
        )

        await store.refresh()

        #expect(store.current == UserEntitlements(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 456),
            productID: "pro"
        ))
        #expect(store.lastFetchedAt == expectedTimestamp)
        #expect(store.lastErrorMessage == nil)
        #expect(client.fetchCallCount == 1)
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

    @Test func concurrentRefreshesShareSingleInFlightRequest() async {
        let client = StubEntitlementsHTTPTransport(
            entitlements: EntitlementsResponse(isPro: true, expiresAt: nil, productID: "pro")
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
