import CryptoKit
import Foundation
import Security

enum PendingAppleTransactionFailure: String, Codable, Equatable, Sendable {
    case network
    case server
    case unauthorized
    case forbidden
    case accountMismatch
    case invalidTransaction
}

struct PendingAppleTransaction: Codable, Equatable, Sendable, Identifiable {
    let id: String
    let userID: String
    let signedTransactionInfo: String
    let createdAt: Date
    var attemptCount: Int
    var nextRetryAt: Date
    var lastFailure: PendingAppleTransactionFailure?

    init(
        signedTransactionInfo: String,
        transactionID: String? = nil,
        userID: String,
        createdAt: Date,
        attemptCount: Int = 0,
        nextRetryAt: Date? = nil,
        lastFailure: PendingAppleTransactionFailure? = nil
    ) {
        self.id = transactionID ?? Self.identifier(for: signedTransactionInfo)
        self.userID = userID
        self.signedTransactionInfo = signedTransactionInfo
        self.createdAt = createdAt
        self.attemptCount = attemptCount
        self.nextRetryAt = nextRetryAt ?? createdAt
        self.lastFailure = lastFailure
    }

    static func identifier(for signedTransactionInfo: String) -> String {
        SHA256.hash(data: Data(signedTransactionInfo.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

protocol SubscriptionSyncQueueStoring: Sendable {
    func transaction(id: String, userID: String) throws -> PendingAppleTransaction?
    func pendingTransactions(for userID: String) throws -> [PendingAppleTransaction]
    func isAcknowledged(id: String, userID: String) throws -> Bool
    func save(_ transaction: PendingAppleTransaction) throws
    func markSynced(id: String, userID: String) throws
}

struct SubscriptionSyncQueueStore: SubscriptionSyncQueueStoring {
    private enum Keys {
        static let transactions = "pending_apple_transactions_v1"
    }

    private struct AcknowledgedTransaction: Codable, Equatable {
        let id: String
        let userID: String
    }

    private struct SyncState: Codable {
        var pendingTransactions: [PendingAppleTransaction]
        var acknowledgedTransactions: [AcknowledgedTransaction]
    }

    private let keychain: any KeychainStoring
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(
        keychain: any KeychainStoring = KeychainStore(
            service: "com.dmcdev.yama.subscription.sync",
            accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ),
        encoder: JSONEncoder = JSONEncoder(),
        decoder: JSONDecoder = JSONDecoder()
    ) {
        self.keychain = keychain
        self.encoder = encoder
        self.decoder = decoder
    }

    func transaction(id: String, userID: String) throws -> PendingAppleTransaction? {
        try loadState().pendingTransactions.first { $0.id == id && $0.userID == userID }
    }

    func pendingTransactions(for userID: String) throws -> [PendingAppleTransaction] {
        try loadState().pendingTransactions.filter { $0.userID == userID }
    }

    func isAcknowledged(id: String, userID: String) throws -> Bool {
        try loadState().acknowledgedTransactions.contains { $0.id == id && $0.userID == userID }
    }

    func save(_ transaction: PendingAppleTransaction) throws {
        var state = try loadState()
        state.pendingTransactions.removeAll { $0.id == transaction.id && $0.userID == transaction.userID }
        state.pendingTransactions.append(transaction)
        try save(state)
    }

    func markSynced(id: String, userID: String) throws {
        var state = try loadState()
        state.pendingTransactions.removeAll { $0.id == id && $0.userID == userID }
        guard !state.acknowledgedTransactions.contains(where: { $0.id == id && $0.userID == userID }) else {
            try save(state)
            return
        }
        state.acknowledgedTransactions.append(AcknowledgedTransaction(id: id, userID: userID))
        try save(state)
    }

    func removeAll(for userID: String) throws {
        var state = try loadState()
        state.pendingTransactions.removeAll { $0.userID == userID }
        state.acknowledgedTransactions.removeAll { $0.userID == userID }
        try save(state)
    }

    private func loadState() throws -> SyncState {
        guard let data = try keychain.get(for: Keys.transactions) else {
            return SyncState(pendingTransactions: [], acknowledgedTransactions: [])
        }
        if let state = try? decoder.decode(SyncState.self, from: data) {
            return state
        }
        return SyncState(
            pendingTransactions: try decoder.decode([PendingAppleTransaction].self, from: data),
            acknowledgedTransactions: []
        )
    }

    private func save(_ state: SyncState) throws {
        guard !state.pendingTransactions.isEmpty || !state.acknowledgedTransactions.isEmpty else {
            try keychain.removeValue(for: Keys.transactions)
            return
        }
        try keychain.set(encoder.encode(state), for: Keys.transactions)
    }
}
