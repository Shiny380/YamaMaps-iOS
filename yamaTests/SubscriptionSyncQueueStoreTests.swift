import Foundation
import Testing
@testable import yama

@MainActor
struct SubscriptionSyncQueueStoreTests {
    @Test func saveAndLoadKeepsTransactionScopedToUser() throws {
        let store = SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        let transaction = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-1",
            createdAt: Date(timeIntervalSince1970: 100)
        )

        try store.save(transaction)

        #expect(try store.pendingTransactions(for: "user-1") == [transaction])
        #expect(try store.pendingTransactions(for: "user-2").isEmpty)
    }

    @Test func saveDeduplicatesSameJWSForSameUser() throws {
        let store = SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        let original = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-1",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        var retry = original
        retry.attemptCount = 2
        retry.lastFailure = .network

        try store.save(original)
        try store.save(retry)

        #expect(try store.pendingTransactions(for: "user-1") == [retry])
    }

    @Test func sameJWSCanRemainQueuedForDifferentUsers() throws {
        let store = SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        let userOne = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-1",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let userTwo = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-2",
            createdAt: Date(timeIntervalSince1970: 100)
        )

        try store.save(userOne)
        try store.save(userTwo)

        #expect(try store.pendingTransactions(for: "user-1") == [userOne])
        #expect(try store.pendingTransactions(for: "user-2") == [userTwo])
    }

    @Test func markSyncedAcknowledgesOnlyRequestedUserTransaction() throws {
        let store = SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        let userOne = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-1",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let userTwo = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-2",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        try store.save(userOne)
        try store.save(userTwo)

        try store.markSynced(id: userOne.id, userID: "user-1")

        #expect(try store.pendingTransactions(for: "user-1").isEmpty)
        #expect(try store.pendingTransactions(for: "user-2") == [userTwo])
        #expect(try store.isAcknowledged(id: userOne.id, userID: "user-1"))
        #expect(try !store.isAcknowledged(id: userOne.id, userID: "user-2"))
    }

    @Test func acknowledgedTransactionSurvivesStoreRecreation() throws {
        let keychain = SharedInMemoryKeychainStore()
        let transaction = PendingAppleTransaction(
            signedTransactionInfo: "jws-one",
            userID: "user-1",
            createdAt: Date(timeIntervalSince1970: 100)
        )
        let store = SubscriptionSyncQueueStore(keychain: keychain)

        try store.save(transaction)
        try store.markSynced(id: transaction.id, userID: transaction.userID)

        let reloadedStore = SubscriptionSyncQueueStore(keychain: keychain)
        #expect(try reloadedStore.isAcknowledged(id: transaction.id, userID: transaction.userID))
    }

    @Test func removeAllDeletesPendingAndAcknowledgedTransactionsForOnlyOneUser() throws {
        let store = SubscriptionSyncQueueStore(keychain: SharedInMemoryKeychainStore())
        let userOne = PendingAppleTransaction(signedTransactionInfo: "jws-one", userID: "user-1", createdAt: Date())
        let userTwo = PendingAppleTransaction(signedTransactionInfo: "jws-two", userID: "user-2", createdAt: Date())
        try store.save(userOne)
        try store.save(userTwo)
        try store.markSynced(id: userOne.id, userID: userOne.userID)

        try store.removeAll(for: "user-1")

        #expect(try store.pendingTransactions(for: "user-1").isEmpty)
        #expect(try !store.isAcknowledged(id: userOne.id, userID: "user-1"))
        #expect(try store.pendingTransactions(for: "user-2") == [userTwo])
    }

    @Test func identifierNeverContainsSignedTransactionContents() {
        let identifier = PendingAppleTransaction.identifier(for: "header.payload.signature")

        #expect(identifier.count == 64)
        #expect(identifier.contains("header") == false)
    }
}
