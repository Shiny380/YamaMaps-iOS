import Foundation
import Observation

@MainActor
enum SubscriptionPurchaseState: Equatable {
    case idle
    case loadingProduct
    case ready(SubscriptionProductDisplay)
    case purchasing
    case pendingApproval
    case verifyingPurchase
    case restoring
    case alreadyPro
    case unavailable(String)
    case failed(String, canRetry: Bool)
}

@MainActor
@Observable
final class SubscriptionCoordinator {
    private let userID: String
    private let configuration: Result<SubscriptionConfiguration, SubscriptionConfigurationError>
    private let storeKit: any StoreKitSubscriptionClient
    private let syncRepository: any AppleSubscriptionSyncing
    private let queue: any SubscriptionSyncQueueStoring
    private let entitlementsStore: EntitlementsStore
    private let now: () -> Date
    private let onEntitlementsChanged: @MainActor () -> Void
    @ObservationIgnored private var transactionUpdatesTask: Task<Void, Never>?
    @ObservationIgnored private var startupTask: Task<Void, Never>?
    private var syncingTransactionIDs: Set<String> = []

    private(set) var state: SubscriptionPurchaseState = .idle

    init(
        userID: String,
        configuration: Result<SubscriptionConfiguration, SubscriptionConfigurationError>,
        storeKit: any StoreKitSubscriptionClient,
        syncRepository: any AppleSubscriptionSyncing,
        queue: any SubscriptionSyncQueueStoring,
        entitlementsStore: EntitlementsStore,
        now: @escaping () -> Date = Date.init,
        onEntitlementsChanged: @escaping @MainActor () -> Void = {}
    ) {
        self.userID = userID
        self.configuration = configuration
        self.storeKit = storeKit
        self.syncRepository = syncRepository
        self.queue = queue
        self.entitlementsStore = entitlementsStore
        self.now = now
        self.onEntitlementsChanged = onEntitlementsChanged
    }

    convenience init(
        userID: String,
        entitlementsStore: EntitlementsStore,
        client: SharedAuthenticatedHTTPClient
    ) {
        self.init(
            userID: userID,
            configuration: Self.defaultConfiguration(),
            storeKit: StoreKitSubscriptionClientAdapter(),
            syncRepository: AppleSubscriptionSyncRepository(client: client),
            queue: SubscriptionSyncQueueStore(),
            entitlementsStore: entitlementsStore
        )
    }

    deinit {
        transactionUpdatesTask?.cancel()
        startupTask?.cancel()
    }

    func start() {
        guard transactionUpdatesTask == nil else {
            return
        }
        transactionUpdatesTask = Task { [weak self] in
            guard let self else { return }
            for await transaction in self.storeKit.transactionUpdates() {
                await self.deliverIfRelevant(transaction)
            }
        }
        startupTask = Task { [weak self] in
            guard let self else { return }
            await self.retryPendingSyncs()
        }
    }

    func stop() {
        transactionUpdatesTask?.cancel()
        transactionUpdatesTask = nil
        startupTask?.cancel()
        startupTask = nil
        state = .idle
    }

    func preparePaywall() async {
        guard !entitlementsStore.current.hasActivePro else {
            state = .alreadyPro
            return
        }
        guard case let .success(configuration) = configuration else {
            state = .unavailable("Subscriptions are not configured yet.")
            return
        }
        state = .loadingProduct
        do {
            guard let product = try await storeKit.loadProduct(id: configuration.productID) else {
                state = .unavailable("Subscription is currently unavailable.")
                return
            }
            state = .ready(product)
        } catch {
            state = .failed("Unable to load subscription options.", canRetry: true)
        }
    }

    func purchase() async {
        guard case let .success(configuration) = configuration else {
            state = .unavailable("Subscriptions are not configured yet.")
            return
        }
        guard let accountToken = UUID(uuidString: userID) else {
            state = .failed("Your account cannot be linked to this purchase.", canRetry: false)
            return
        }

        state = .purchasing
        do {
            switch try await storeKit.purchase(productID: configuration.productID, appAccountToken: accountToken) {
            case let .verified(transaction):
                await deliver(transaction)
            case .unverified:
                state = .failed("Apple could not verify this purchase.", canRetry: true)
            case .pending:
                state = .pendingApproval
            case .userCancelled:
                await preparePaywall()
            }
        } catch {
            state = .failed("Purchase could not be completed.", canRetry: true)
        }
    }

    func restore() async {
        state = .restoring
        do {
            try await storeKit.syncAppStore()
            await syncCurrentEntitlements(force: true)
            if !entitlementsStore.current.hasActivePro, case .restoring = state {
                await preparePaywall()
            }
        } catch {
            state = .failed("Unable to restore purchases.", canRetry: true)
        }
    }

    func retryPendingSyncs() async {
        guard case .success = configuration else { return }
        guard let pending = try? queue.pendingTransactions(for: userID) else { return }
        for transaction in pending where transaction.nextRetryAt <= now() {
            await syncQueuedTransaction(transaction)
        }
    }

    func syncCurrentEntitlements(force: Bool = false) async {
        for transaction in await storeKit.currentEntitlements() {
            await deliverIfRelevant(transaction, force: force)
        }
    }

    private func deliverIfRelevant(_ transaction: VerifiedAppleSubscriptionTransaction, force: Bool = false) async {
        guard case let .success(configuration) = configuration,
              transaction.productID == configuration.productID else {
            return
        }
        await deliver(transaction, force: force)
    }

    private func deliver(_ transaction: VerifiedAppleSubscriptionTransaction, force: Bool = false) async {
        let transactionID = transaction.id
        if !force, (try? queue.isAcknowledged(id: transactionID, userID: userID)) == true {
            await transaction.finish()
            return
        }
        if let queued = try? queue.transaction(id: transactionID, userID: userID),
           queued.nextRetryAt == .distantFuture,
           let failure = queued.lastFailure {
            state = .failed(failureMessage(for: failure), canRetry: false)
            return
        }
        guard syncingTransactionIDs.insert(transactionID).inserted else {
            return
        }
        defer { syncingTransactionIDs.remove(transactionID) }

        state = .verifyingPurchase
        let pending = PendingAppleTransaction(
            signedTransactionInfo: transaction.signedTransactionInfo,
            transactionID: transactionID,
            userID: userID,
            createdAt: now()
        )
        do {
            try queue.save(pending)
            let response = try await syncRepository.sync(signedTransactionInfo: pending.signedTransactionInfo)
            let didChange = entitlementsStore.applyVerifiedEntitlements(response.entitlements)
            if didChange {
                onEntitlementsChanged()
            }
            try queue.markSynced(id: pending.id, userID: userID)
            await transaction.finish()
            state = entitlementsStore.current.hasActivePro
                ? .alreadyPro
                : .failed("Purchase verification did not grant Pro access.", canRetry: true)
        } catch {
            await recordFailure(for: pending, error: error)
        }
    }

    private func syncQueuedTransaction(_ transaction: PendingAppleTransaction) async {
        guard syncingTransactionIDs.insert(transaction.id).inserted else {
            return
        }
        defer { syncingTransactionIDs.remove(transaction.id) }

        do {
            let response = try await syncRepository.sync(signedTransactionInfo: transaction.signedTransactionInfo)
            let didChange = entitlementsStore.applyVerifiedEntitlements(response.entitlements)
            if didChange {
                onEntitlementsChanged()
            }
            try queue.markSynced(id: transaction.id, userID: userID)
            if entitlementsStore.current.hasActivePro {
                state = .alreadyPro
            }
        } catch {
            await recordFailure(for: transaction, error: error)
        }
    }

    private func recordFailure(for transaction: PendingAppleTransaction, error: Error) async {
        var retry = transaction
        retry.attemptCount += 1
        let failure = failureCategory(for: error)
        retry.lastFailure = failure
        retry.nextRetryAt = retryDate(for: failure, attemptCount: retry.attemptCount)
        try? queue.save(retry)
        switch failure {
        case .invalidTransaction, .forbidden, .accountMismatch:
            state = .failed(failureMessage(for: failure), canRetry: false)
        case .network, .server, .unauthorized:
            state = .failed("Purchase is pending verification.", canRetry: true)
        }
    }

    private func failureCategory(for error: Error) -> PendingAppleTransactionFailure {
        guard let error = error as? AppleSubscriptionSyncError else {
            return .network
        }
        switch error {
        case .invalidTransaction, .invalidResponse, .invalidRequest:
            return .invalidTransaction
        case .unauthorized:
            return .unauthorized
        case .forbidden:
            return .forbidden
        case .accountMismatch:
            return .accountMismatch
        case .server:
            return .server
        }
    }

    private func retryDate(for failure: PendingAppleTransactionFailure, attemptCount: Int) -> Date {
        switch failure {
        case .invalidTransaction, .forbidden, .accountMismatch:
            return Date.distantFuture
        case .network, .server, .unauthorized:
            let delays: [TimeInterval] = [30, 120, 600, 3_600, 21_600]
            return now().addingTimeInterval(delays[min(attemptCount - 1, delays.count - 1)])
        }
    }

    static func defaultConfiguration() -> Result<SubscriptionConfiguration, SubscriptionConfigurationError> {
        do {
            return .success(try SubscriptionConfiguration())
        } catch let error as SubscriptionConfigurationError {
            return .failure(error)
        } catch {
            return .failure(.missingProductID)
        }
    }

    private func failureMessage(for failure: PendingAppleTransactionFailure) -> String {
        switch failure {
        case .accountMismatch:
            "This subscription is linked to another account. Contact support@yamamaps.com."
        case .forbidden:
            "This purchase could not be linked to your account."
        case .invalidTransaction:
            "Apple could not verify this purchase."
        case .network, .server, .unauthorized:
            "Purchase is pending verification."
        }
    }
}
