import Foundation
import OSLog
import StoreKit

struct SubscriptionProductDisplay: Equatable, Sendable {
    let id: String
    let displayName: String
    let description: String
    let displayPrice: String
    let subscriptionPeriod: String?
}

struct VerifiedAppleSubscriptionTransaction: Sendable {
    let id: String
    let productID: String
    let signedTransactionInfo: String
    let finish: @Sendable () async -> Void

    init(
        productID: String,
        signedTransactionInfo: String,
        id: String? = nil,
        finish: @escaping @Sendable () async -> Void
    ) {
        self.id = id ?? PendingAppleTransaction.identifier(for: signedTransactionInfo)
        self.productID = productID
        self.signedTransactionInfo = signedTransactionInfo
        self.finish = finish
    }
}

enum StoreKitPurchaseOutcome: Sendable {
    case verified(VerifiedAppleSubscriptionTransaction)
    case unverified
    case pending
    case userCancelled
}

protocol StoreKitSubscriptionClient: Sendable {
    func loadProduct(id: String) async throws -> SubscriptionProductDisplay?
    func purchase(productID: String, appAccountToken: UUID) async throws -> StoreKitPurchaseOutcome
    func syncAppStore() async throws
    func currentEntitlements() async -> [VerifiedAppleSubscriptionTransaction]
    func transactionUpdates() -> AsyncStream<VerifiedAppleSubscriptionTransaction>
}

struct StoreKitSubscriptionClientAdapter: StoreKitSubscriptionClient {
    private static let logger = Logger(subsystem: "com.dmcdev.yama", category: "StoreKit")

    func loadProduct(id: String) async throws -> SubscriptionProductDisplay? {
        guard let product = try await Product.products(for: [id]).first,
              product.type == .autoRenewable else {
            Self.logger.error("StoreKit product unavailable: \(id, privacy: .public)")
            return nil
        }
        Self.logger.notice("StoreKit product loaded: \(id, privacy: .public)")
        return SubscriptionProductDisplay(
            id: product.id,
            displayName: product.displayName,
            description: product.description,
            displayPrice: product.displayPrice,
            subscriptionPeriod: product.subscription.map(subscriptionPeriodDescription)
        )
    }

    func purchase(productID: String, appAccountToken: UUID) async throws -> StoreKitPurchaseOutcome {
        guard let product = try await Product.products(for: [productID]).first,
              product.type == .autoRenewable else {
            Self.logger.error("StoreKit purchase product unavailable: \(productID, privacy: .public)")
            return .userCancelled
        }

        Self.logger.notice("StoreKit purchase started: \(productID, privacy: .public)")
        do {
            switch try await product.purchase(options: [.appAccountToken(appAccountToken)]) {
            case let .success(result):
                guard case .verified = result else {
                    Self.logger.error("StoreKit purchase returned unverified transaction")
                    return .unverified
                }
                Self.logger.notice("StoreKit purchase returned verified transaction")
                return .verified(verifiedTransaction(from: result))
            case .pending:
                Self.logger.notice("StoreKit purchase pending approval")
                return .pending
            case .userCancelled:
                Self.logger.notice("StoreKit purchase cancelled")
                return .userCancelled
            @unknown default:
                Self.logger.error("StoreKit purchase returned unknown result")
                return .userCancelled
            }
        } catch {
            Self.logger.error("StoreKit purchase failed: \(error.localizedDescription, privacy: .public)")
            throw error
        }
    }

    func syncAppStore() async throws {
        try await AppStore.sync()
    }

    func currentEntitlements() async -> [VerifiedAppleSubscriptionTransaction] {
        var transactions: [VerifiedAppleSubscriptionTransaction] = []
        for await result in Transaction.currentEntitlements {
            if case .verified = result {
                transactions.append(verifiedTransaction(from: result))
            }
        }
        return transactions
    }

    func transactionUpdates() -> AsyncStream<VerifiedAppleSubscriptionTransaction> {
        AsyncStream { continuation in
            let task = Task {
                for await result in Transaction.updates {
                    guard case .verified = result else {
                        continue
                    }
                    continuation.yield(verifiedTransaction(from: result))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func subscriptionPeriodDescription(_ subscription: Product.SubscriptionInfo) -> String {
        let period = subscription.subscriptionPeriod
        let unit: String
        switch period.unit {
        case .day: unit = period.value == 1 ? "day" : "days"
        case .week: unit = period.value == 1 ? "week" : "weeks"
        case .month: unit = period.value == 1 ? "month" : "months"
        case .year: unit = period.value == 1 ? "year" : "years"
        @unknown default: unit = "period"
        }
        return "\(period.value) \(unit)"
    }

    private func verifiedTransaction(
        from result: VerificationResult<Transaction>
    ) -> VerifiedAppleSubscriptionTransaction {
        guard case let .verified(transaction) = result else {
            preconditionFailure("Expected verified StoreKit transaction")
        }
        return VerifiedAppleSubscriptionTransaction(
            productID: transaction.productID,
            signedTransactionInfo: result.jwsRepresentation,
            id: String(transaction.id),
            finish: { await transaction.finish() }
        )
    }
}
