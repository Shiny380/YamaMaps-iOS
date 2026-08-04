import Foundation
import Testing
@testable import yama

@MainActor
struct EntitlementsStoreTests {
    @Test func refreshLoadsCurrentEntitlementsAndTimestamp() async {
        let client = StubEntitlementsSupabaseClient(
            row: EntitlementsRPCRow(
                isPro: true,
                expiresAt: Date(timeIntervalSince1970: 456),
                productID: "pro"
            )
        )
        let repository = EntitlementsRepository(
            clientProvider: StubEntitlementsSupabaseClientProvider(client: client)
        )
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
        let client = StubEntitlementsSupabaseClient(
            row: EntitlementsRPCRow(isPro: false, expiresAt: nil, productID: nil)
        )
        let repository = EntitlementsRepository(
            clientProvider: StubEntitlementsSupabaseClientProvider(client: client)
        )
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

    @Test func clearResetsStateToFree() async {
        let store = EntitlementsStore(
            repository: EntitlementsRepository(
                clientProvider: StubEntitlementsSupabaseClientProvider(
                    client: StubEntitlementsSupabaseClient(
                        row: EntitlementsRPCRow(isPro: true, expiresAt: nil, productID: "pro")
                    )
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
}
