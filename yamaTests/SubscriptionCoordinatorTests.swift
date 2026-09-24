import Foundation
import Testing
@testable import yama

@MainActor
struct SubscriptionCoordinatorTests {
    @Test func preparePaywallShowsUnavailableWhenProductConfigMissing() async {
        let storeKit = StubStoreKitSubscriptionClient()
        let coordinator = makeCoordinator(
            configuration: .failure(.missingProductID),
            storeKit: storeKit
        )

        await coordinator.preparePaywall()

        #expect(coordinator.state == .unavailable("Subscriptions are not configured yet."))
        #expect(storeKit.loadedProductIDs.isEmpty)
    }

    @Test func purchaseUsesBackendUserUUIDAsAppAccountToken() async throws {
        let userID = "8A07DEB5-52E3-4483-8F95-7009A2DA97B0"
        let storeKit = StubStoreKitSubscriptionClient()
        storeKit.purchaseOutcome = .pending
        let coordinator = makeCoordinator(
            userID: userID,
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit
        )

        await coordinator.purchase()

        #expect(storeKit.purchaseRequests.count == 1)
        #expect(storeKit.purchaseRequests[0].0 == "pro")
        #expect(storeKit.purchaseRequests[0].1 == UUID(uuidString: userID)!)
        #expect(coordinator.state == .pendingApproval)
    }

    @Test func purchaseRejectsNonUUIDBackendUserBeforeStoreKit() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        let coordinator = makeCoordinator(
            userID: "not-a-uuid",
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit
        )

        await coordinator.purchase()

        #expect(storeKit.purchaseRequests.isEmpty)
        #expect(coordinator.state == .failed("Your account cannot be linked to this purchase.", canRetry: false))
    }

    @Test func duplicateVerifiedTransactionsSyncOnlyOnce() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        storeKit.purchaseOutcome = .verified(VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "apple-jws",
            finish: {}
        ))
        let sync = StubAppleSubscriptionSyncRepository()
        sync.responseDelayNanoseconds = 100_000_000
        let coordinator = makeCoordinator(
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            sync: sync
        )

        async let first: Void = coordinator.purchase()
        async let second: Void = coordinator.purchase()
        _ = await (first, second)

        #expect(sync.signedTransactions == ["apple-jws"])
    }

    @Test func verifiedSyncResponseGrantsProWithoutFollowUpEntitlementFetch() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        storeKit.purchaseOutcome = .verified(VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "apple-jws",
            finish: {}
        ))
        let coordinator = makeCoordinator(
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            entitlements: EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil)
        )

        await coordinator.purchase()

        #expect(coordinator.state == .alreadyPro)
    }

    @Test func terminalSyncFailureIsNotRetriedFromCurrentEntitlements() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        let transaction = VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "apple-jws",
            finish: {}
        )
        storeKit.purchaseOutcome = .verified(transaction)
        storeKit.currentTransactions = [transaction]
        let sync = StubAppleSubscriptionSyncRepository()
        sync.error = .accountMismatch
        let coordinator = makeCoordinator(
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            sync: sync
        )

        await coordinator.purchase()
        await coordinator.syncCurrentEntitlements()

        #expect(sync.signedTransactions == ["apple-jws"])
        #expect(coordinator.state == .failed("This subscription is linked to another account. Contact support@yamamaps.com.", canRetry: false))
    }

    @Test func startupDoesNotDeliverCurrentEntitlements() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        storeKit.currentTransactions = [VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "current-jws",
            finish: {}
        )]
        let sync = StubAppleSubscriptionSyncRepository()
        let coordinator = makeCoordinator(
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            sync: sync
        )

        coordinator.start()
        try? await Task.sleep(for: .milliseconds(50))
        coordinator.stop()

        #expect(sync.signedTransactions.isEmpty)
    }

    @Test func verifiedPurchaseQueuesSyncAndFinishesAfterBackendAccepts() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        let finishRecorder = FinishRecorder()
        storeKit.purchaseOutcome = .verified(VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "apple-jws",
            finish: { await finishRecorder.markFinished() }
        ))
        let sync = StubAppleSubscriptionSyncRepository()
        let keychain = SharedInMemoryKeychainStore()
        let queue = SubscriptionSyncQueueStore(keychain: keychain)
        let coordinator = makeCoordinator(
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            sync: sync,
            queue: queue
        )

        await coordinator.purchase()

        #expect(sync.signedTransactions == ["apple-jws"])
        #expect(try queue.pendingTransactions(for: "8A07DEB5-52E3-4483-8F95-7009A2DA97B0").isEmpty)
        #expect(try queue.isAcknowledged(
            id: PendingAppleTransaction.identifier(for: "apple-jws"),
            userID: "8A07DEB5-52E3-4483-8F95-7009A2DA97B0"
        ))
        await coordinator.syncCurrentEntitlements()
        #expect(sync.signedTransactions == ["apple-jws"])
        #expect(await finishRecorder.isFinished)
        #expect(coordinator.state == .alreadyPro)
    }

    @Test func knownAppleTransactionIDIsNotResyncedWhenJWSRepresentationChanges() async throws {
        let storeKit = StubStoreKitSubscriptionClient()
        storeKit.purchaseOutcome = .verified(VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "purchase-jws",
            id: "apple-transaction-id",
            finish: {}
        ))
        storeKit.currentTransactions = [VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "current-jws",
            id: "apple-transaction-id",
            finish: {}
        )]
        let sync = StubAppleSubscriptionSyncRepository()
        let coordinator = makeCoordinator(
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            sync: sync
        )

        await coordinator.purchase()
        await coordinator.syncCurrentEntitlements()

        #expect(sync.signedTransactions == ["purchase-jws"])
    }

    @Test func forcedCurrentEntitlementsSyncResendsAcknowledgedTransaction() async throws {
        let transaction = VerifiedAppleSubscriptionTransaction(
            productID: "pro",
            signedTransactionInfo: "current-jws",
            finish: {}
        )
        let storeKit = StubStoreKitSubscriptionClient()
        storeKit.currentTransactions = [transaction]
        let sync = StubAppleSubscriptionSyncRepository()
        let queue = SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        let userID = "8A07DEB5-52E3-4483-8F95-7009A2DA97B0"
        let transactionID = PendingAppleTransaction.identifier(for: "current-jws")
        try queue.markSynced(id: transactionID, userID: userID)
        let coordinator = makeCoordinator(
            userID: userID,
            configuration: .success(try SubscriptionConfiguration(productID: "pro")),
            storeKit: storeKit,
            sync: sync,
            queue: queue
        )

        await coordinator.syncCurrentEntitlements(force: true)

        #expect(sync.signedTransactions == ["current-jws"])
    }

    private func makeCoordinator(
        userID: String = "8A07DEB5-52E3-4483-8F95-7009A2DA97B0",
        configuration: Result<SubscriptionConfiguration, SubscriptionConfigurationError>,
        storeKit: StubStoreKitSubscriptionClient,
        sync: StubAppleSubscriptionSyncRepository? = nil,
        queue: (any SubscriptionSyncQueueStoring)? = nil,
        entitlements: EntitlementsResponse = EntitlementsResponse(
            isPro: true,
            expiresAt: Date(timeIntervalSince1970: 2_000_000_000),
            productID: "pro"
        )
    ) -> SubscriptionCoordinator {
        let resolvedSync = sync ?? StubAppleSubscriptionSyncRepository()
        let resolvedQueue = queue ?? SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        return SubscriptionCoordinator(
            userID: userID,
            configuration: configuration,
            storeKit: storeKit,
            syncRepository: resolvedSync,
            queue: resolvedQueue,
            entitlementsStore: EntitlementsStore(
                repository: makeEntitlementsRepository(
                    transport: StubEntitlementsHTTPTransport(
                        entitlements: entitlements
                    )
                )
            )
        )
    }
}

private actor FinishRecorder {
    private(set) var isFinished = false

    func markFinished() {
        isFinished = true
    }
}

private final class StubStoreKitSubscriptionClient: StoreKitSubscriptionClient, @unchecked Sendable {
    var loadedProductIDs: [String] = []
    var purchaseRequests: [(String, UUID)] = []
    var purchaseOutcome: StoreKitPurchaseOutcome = .userCancelled
    var currentTransactions: [VerifiedAppleSubscriptionTransaction] = []

    func loadProduct(id: String) async throws -> SubscriptionProductDisplay? {
        loadedProductIDs.append(id)
        return nil
    }

    func purchase(productID: String, appAccountToken: UUID) async throws -> StoreKitPurchaseOutcome {
        purchaseRequests.append((productID, appAccountToken))
        return purchaseOutcome
    }

    func syncAppStore() async throws {}

    func currentEntitlements() async -> [VerifiedAppleSubscriptionTransaction] {
        currentTransactions
    }

    func transactionUpdates() -> AsyncStream<VerifiedAppleSubscriptionTransaction> {
        AsyncStream { $0.finish() }
    }
}

@MainActor
private final class StubAppleSubscriptionSyncRepository: AppleSubscriptionSyncing {
    var signedTransactions: [String] = []
    var responseDelayNanoseconds: UInt64 = 0
    var error: AppleSubscriptionSyncError?
    var response = AppleSubscriptionSyncResponse(
        provider: "apple",
        productID: "pro",
        isPro: true,
        expiresAt: Date(timeIntervalSince1970: 2_000_000_000),
        lastVerifiedAt: nil
    )

    func sync(signedTransactionInfo: String) async throws -> AppleSubscriptionSyncResponse {
        signedTransactions.append(signedTransactionInfo)
        if let error {
            throw error
        }
        if responseDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: responseDelayNanoseconds)
        }
        return response
    }
}
