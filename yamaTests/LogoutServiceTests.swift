import Foundation
import Testing
@testable import yama

@MainActor
struct LogoutServiceTests {

    @Test func logoutCallsBackendSignOutEndpoint() async throws {
        let userStorage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        var cachedUserStore = CachedUserStore(storage: userStorage)
        try cachedUserStore.saveUser(User(id: "user-1", displayName: nil, email: "user@example.com"))
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
        let performer = StubAuthRequestPerformer(
            result: .success(AuthHTTPResponse(statusCode: 200, headers: [:], body: Data()))
        )
        let cleaner = RecordingGoogleCredentialCleaner()
        var service = LogoutService(
            cachedUserStore: cachedUserStore,
            tokenStore: tokenStore,
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com/")),
            requestPerformer: performer,
            googleCredentialCleaner: cleaner
        )

        try await service.logout()

        #expect(performer.calls.count == 1)
        #expect(performer.calls[0].url.absoluteString == "https://example.com/v0/auth/signout")
        #expect(performer.calls[0].headers["st-auth-mode"] == "header")
        #expect(performer.calls[0].headers["Authorization"] == "Bearer access-token")
        #expect(String(decoding: performer.calls[0].body, as: UTF8.self) == "{}")
        #expect(cleaner.clearCallCount == 1)
    }

    @Test func logoutClearsLocalAuthWhenBackendFails() async throws {
        let userStorage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        var cachedUserStore = CachedUserStore(storage: userStorage)
        try cachedUserStore.saveUser(User(id: "user-1", displayName: nil, email: "user@example.com"))
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
        let performer = StubAuthRequestPerformer(result: .failure(StubFailure(message: "offline")))
        let cleaner = RecordingGoogleCredentialCleaner()
        var service = LogoutService(
            cachedUserStore: cachedUserStore,
            tokenStore: tokenStore,
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com")),
            requestPerformer: performer,
            googleCredentialCleaner: cleaner
        )

        try await service.logout()

        var reloadedUserStore = CachedUserStore(storage: userStorage)
        #expect(try reloadedUserStore.loadUser() == nil)
        #expect(try tokenStore.loadTokens() == nil)
        #expect(cleaner.clearCallCount == 1)
    }

    @Test func logoutStillClearsLocalAuthWhenGoogleCleanupRunsBestEffort() async throws {
        let userStorage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        var cachedUserStore = CachedUserStore(storage: userStorage)
        try cachedUserStore.saveUser(User(id: "user-1", displayName: nil, email: "user@example.com"))
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
        let performer = StubAuthRequestPerformer(
            result: .success(AuthHTTPResponse(statusCode: 500, headers: [:], body: Data()))
        )
        let cleaner = RecordingGoogleCredentialCleaner()
        var service = LogoutService(
            cachedUserStore: cachedUserStore,
            tokenStore: tokenStore,
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com")),
            requestPerformer: performer,
            googleCredentialCleaner: cleaner
        )

        try await service.logout()

        var reloadedUserStore = CachedUserStore(storage: userStorage)
        #expect(try reloadedUserStore.loadUser() == nil)
        #expect(try tokenStore.loadTokens() == nil)
        #expect(cleaner.clearCallCount == 1)
    }
}

private final class RecordingGoogleCredentialCleaner: GoogleCredentialStateCleaning {
    var clearCallCount = 0

    func clearCredentialState() async {
        clearCallCount += 1
    }
}
