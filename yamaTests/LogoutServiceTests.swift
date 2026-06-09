import Foundation
import Testing
@testable import yama

@MainActor
struct LogoutServiceTests {

    @Test func logoutCallsBackendSignOutEndpoint() async throws {
        let fixture = try makeFixture(serverURL: "https://example.com/")
        var service = LogoutService(
            cachedUserStore: fixture.cachedUserStore,
            tokenStore: fixture.tokenStore,
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: fixture.serverURL)),
            requestPerformer: fixture.performer,
            googleCredentialCleaner: fixture.cleaner
        )

        try await service.logout()

        #expect(fixture.performer.calls.count == 1)
        #expect(fixture.performer.calls[0].url.absoluteString == "https://example.com/v0/auth/signout")
        #expect(fixture.performer.calls[0].headers["st-auth-mode"] == "header")
        #expect(fixture.performer.calls[0].headers["Authorization"] == "Bearer access-token")
        #expect(String(decoding: fixture.performer.calls[0].body, as: UTF8.self) == "{}")
        #expect(fixture.cleaner.clearCallCount == 1)
    }

    @Test func logoutClearsLocalAuthWhenBackendFails() async throws {
        let fixture = try makeFixture(
            serverURL: "https://example.com",
            result: .failure(StubFailure(message: "offline"))
        )
        var service = LogoutService(
            cachedUserStore: fixture.cachedUserStore,
            tokenStore: fixture.tokenStore,
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: fixture.serverURL)),
            requestPerformer: fixture.performer,
            googleCredentialCleaner: fixture.cleaner
        )

        try await service.logout()

        var reloadedUserStore = CachedUserStore(storage: fixture.userStorage)
        #expect(try reloadedUserStore.loadUser() == nil)
        #expect(try fixture.tokenStore.loadTokens() == nil)
        #expect(fixture.cleaner.clearCallCount == 1)
    }

    @Test func logoutStillClearsLocalAuthWhenGoogleCleanupRunsBestEffort() async throws {
        let fixture = try makeFixture(
            serverURL: "https://example.com",
            result: .success(AuthHTTPResponse(statusCode: 500, headers: [:], body: Data()))
        )
        var service = LogoutService(
            cachedUserStore: fixture.cachedUserStore,
            tokenStore: fixture.tokenStore,
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: fixture.serverURL)),
            requestPerformer: fixture.performer,
            googleCredentialCleaner: fixture.cleaner
        )

        try await service.logout()

        var reloadedUserStore = CachedUserStore(storage: fixture.userStorage)
        #expect(try reloadedUserStore.loadUser() == nil)
        #expect(try fixture.tokenStore.loadTokens() == nil)
        #expect(fixture.cleaner.clearCallCount == 1)
    }

    @Test func logoutUsesRuntimeOverrideServerWhenConfigured() async throws {
        let fixture = try makeFixture(serverURL: "https://example.com")
        let runtimeEnvironment = RuntimeServerEnvironment(
            configProvider: StubServerBaseURLProvider(serverURL: fixture.serverURL),
            allowsRuntimeOverride: true
        )
        try runtimeEnvironment.applyDebugOverride(" https://debug.example.com/ ")
        var service = LogoutService(
            cachedUserStore: fixture.cachedUserStore,
            tokenStore: fixture.tokenStore,
            configuration: AuthServerConfiguration(environmentProvider: runtimeEnvironment),
            requestPerformer: fixture.performer,
            googleCredentialCleaner: fixture.cleaner
        )

        try await service.logout()

        #expect(fixture.performer.calls.count == 1)
        #expect(fixture.performer.calls[0].url.absoluteString == "https://debug.example.com/v0/auth/signout")
        #expect(fixture.cleaner.clearCallCount == 1)
    }

    private func makeFixture(
        serverURL: String,
        result: Result<AuthHTTPResponse, Error> = .success(AuthHTTPResponse(statusCode: 200, headers: [:], body: Data()))
    ) throws -> LogoutServiceFixture {
        let userStorage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        var cachedUserStore = CachedUserStore(storage: userStorage)
        try cachedUserStore.saveUser(User(id: "user-1", displayName: nil, email: "user@example.com"))
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
        return LogoutServiceFixture(
            userStorage: userStorage,
            cachedUserStore: cachedUserStore,
            tokenStore: tokenStore,
            performer: StubAuthRequestPerformer(result: result),
            cleaner: RecordingGoogleCredentialCleaner(),
            serverURL: serverURL
        )
    }
}

private struct LogoutServiceFixture {
    let userStorage: SharedInMemoryKeyValueStore
    let cachedUserStore: CachedUserStore
    let tokenStore: SecureTokenStore
    let performer: StubAuthRequestPerformer
    let cleaner: RecordingGoogleCredentialCleaner
    let serverURL: String
}

private final class RecordingGoogleCredentialCleaner: GoogleCredentialStateCleaning {
    var clearCallCount = 0

    func clearCredentialState() async {
        clearCallCount += 1
    }
}
