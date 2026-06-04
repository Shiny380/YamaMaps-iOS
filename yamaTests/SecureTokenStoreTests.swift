import Foundation
import Testing
@testable import yama

@MainActor
struct SecureTokenStoreTests {

    @Test func saveAndLoadBothTokens() throws {
        let keychain = InMemoryKeychainStore()
        let store = SecureTokenStore(keychain: keychain)

        try store.saveTokens(SessionTokens(accessToken: "access-1", refreshToken: "refresh-1"))
        let tokens = try store.loadTokens()

        #expect(tokens == SessionTokens(accessToken: "access-1", refreshToken: "refresh-1"))
    }

    @Test func saveWithoutRefreshTokenPreservesExistingRefreshToken() throws {
        let keychain = InMemoryKeychainStore()
        let store = SecureTokenStore(keychain: keychain)

        try store.saveTokens(SessionTokens(accessToken: "access-1", refreshToken: "refresh-1"))
        try store.saveTokens(SessionTokens(accessToken: "access-2"))

        #expect(try store.accessToken() == "access-2")
        #expect(try store.refreshToken() == "refresh-1")
        #expect(try store.loadTokens() == SessionTokens(accessToken: "access-2", refreshToken: "refresh-1"))
    }

    @Test func clearRemovesAccessAndRefreshTokens() throws {
        let keychain = InMemoryKeychainStore()
        let store = SecureTokenStore(keychain: keychain)

        try store.saveTokens(SessionTokens(accessToken: "access", refreshToken: "refresh"))
        try store.clear()

        #expect(try store.accessToken() == nil)
        #expect(try store.refreshToken() == nil)
        #expect(try store.loadTokens() == nil)
    }

    @Test func loadTokensRequiresAccessToken() throws {
        let keychain = InMemoryKeychainStore()
        let store = SecureTokenStore(keychain: keychain)

        try keychain.set(Data("refresh-only".utf8), for: "refresh_token")

        #expect(try store.accessToken() == nil)
        #expect(try store.refreshToken() == "refresh-only")
        #expect(try store.loadTokens() == nil)
    }
}

private final class InMemoryKeychainStore: KeychainStoring {
    private var values: [String: Data] = [:]

    func set(_ value: Data, for key: String) throws {
        values[key] = value
    }

    func get(for key: String) throws -> Data? {
        values[key]
    }

    func removeValue(for key: String) throws {
        values.removeValue(forKey: key)
    }
}
