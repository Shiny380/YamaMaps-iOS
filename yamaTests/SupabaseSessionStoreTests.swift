import Foundation
import Testing
@testable import yama

struct SupabaseSessionStoreTests {

    @Test func storesRetrievesAndRemovesSessionPayloads() throws {
        let keychain = SharedInMemoryKeychainStore()
        let store = SupabaseSessionStore(keychain: keychain)
        let value = Data("session-data".utf8)

        try store.store(key: "sb-test-auth-token", value: value)
        #expect(try store.retrieve(key: "sb-test-auth-token") == value)
        #expect(try store.contains(key: "sb-test-auth-token"))

        try store.remove(key: "sb-test-auth-token")
        #expect(try store.retrieve(key: "sb-test-auth-token") == nil)
        #expect(try store.contains(key: "sb-test-auth-token") == false)
    }
}
