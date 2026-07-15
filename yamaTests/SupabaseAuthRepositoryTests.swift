import Foundation
import Supabase
import Testing
@testable import yama

@MainActor
struct SupabaseAuthRepositoryTests {

    @Test func restoreSessionClearsLocalStateWhenNoSupabaseSessionExists() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        try cachedUserStore.saveUser(User(id: "cached-user", displayName: "Cached", email: "cached@example.com"))

        let keychain = SharedInMemoryKeychainStore()
        try keychain.set(Data("session".utf8), for: SupabaseAuthRepository.sessionStorageKey)
        let repository = SupabaseAuthRepository(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: StubSupabaseAuthClient(currentSession: nil)),
            sessionStore: SupabaseSessionStore(keychain: keychain),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let restoredUser = await repository.restoreSession()

        #expect(restoredUser == nil)
        #expect(storage.values["user"] == nil)
        #expect(keychain.values[SupabaseAuthRepository.sessionStorageKey] == nil)
    }

    @Test func restoreSessionRefreshesAndPersistsCurrentUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionUser = makeSupabaseUser(email: "old@example.com")
        let refreshedUser = makeSupabaseUser(
            email: "new@example.com",
            metadata: ["full_name": .string("Taylor Lane")]
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(
                client: StubSupabaseAuthClient(
                    currentSession: makeSession(user: sessionUser),
                    currentUser: sessionUser,
                    userResult: .success(refreshedUser)
                )
            ),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let restoredUser = await repository.restoreSession()

        #expect(restoredUser == User(
            id: refreshedUser.id.uuidString.lowercased(),
            displayName: "Taylor Lane",
            email: "new@example.com"
        ))
        var persistedUserStore = CachedUserStore(storage: storage)
        let persistedUser = try persistedUserStore.loadUser()
        #expect(persistedUser == restoredUser)
    }

    @Test func restoreSessionFallsBackToSessionUserWhenRefreshFails() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionUser = makeSupabaseUser(
            email: "fallback@example.com",
            metadata: ["display_name": .string("Fallback User")]
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(
                client: StubSupabaseAuthClient(
                    currentSession: makeSession(user: sessionUser),
                    currentUser: sessionUser,
                    userResult: .failure(StubFailure(message: "refresh failed"))
                )
            ),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let restoredUser = await repository.restoreSession()

        #expect(restoredUser == User(
            id: sessionUser.id.uuidString.lowercased(),
            displayName: "Fallback User",
            email: "fallback@example.com"
        ))
    }

    @Test func requestEmailOtpUsesSupabaseOtpFlow() async throws {
        let client = StubSupabaseAuthClient(currentSession: nil)
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        try await repository.requestEmailOtp(email: "user@example.com")

        #expect(client.otpRequests == [OTPRequest(email: "user@example.com", shouldCreateUser: true)])
    }

    @Test func verifyEmailOtpUsesEmailTypeAndPersistsUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let verifiedUser = makeSupabaseUser(email: nil)
        let client = StubSupabaseAuthClient(
            currentSession: nil,
            verifyOTPResult: .success(.session(makeSession(user: verifiedUser)))
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let user = try await repository.verifyEmailOtp(email: "user@example.com", otpCode: "123456")

        #expect(client.verifyOTPCalls == [VerifyOTPCall(email: "user@example.com", token: "123456", type: .email)])
        #expect(user == User(
            id: verifiedUser.id.uuidString.lowercased(),
            displayName: nil,
            email: "user@example.com"
        ))
        var persistedUserStore = CachedUserStore(storage: storage)
        let persistedUser = try persistedUserStore.loadUser()
        #expect(persistedUser == user)
    }

    @Test func verifyEmailOtpFailsWhenSupabaseReturnsVerifiedUserWithoutSession() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let verifiedUser = makeSupabaseUser(email: "user@example.com")
        let client = StubSupabaseAuthClient(
            currentSession: nil,
            verifyOTPResult: .success(.user(verifiedUser))
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        await #expect(throws: SupabaseAuthRepositoryError.emailOTPVerifiedWithoutSession) {
            try await repository.verifyEmailOtp(email: "user@example.com", otpCode: "123456")
        }

        #expect(client.verifyOTPCalls == [VerifyOTPCall(email: "user@example.com", token: "123456", type: .email)])
        var persistedUserStore = CachedUserStore(storage: storage)
        let persistedUser = try persistedUserStore.loadUser()
        #expect(persistedUser == nil)
    }

    @Test func signInWithGooglePassesNonceAndPersistsRefreshedUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionUser = makeSupabaseUser(email: "session@example.com")
        let refreshedUser = makeSupabaseUser(
            email: "google@example.com",
            metadata: ["name": .string("Google User")]
        )
        let client = StubSupabaseAuthClient(
            currentSession: makeSession(user: sessionUser),
            currentUser: sessionUser,
            userResult: .success(refreshedUser)
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let user = try await repository.signInWithGoogle(idToken: "google-token", nonce: "nonce-123")

        #expect(client.idTokenCredentials == [
            OpenIDConnectCredentials(provider: .google, idToken: "google-token", nonce: "nonce-123")
        ])
        #expect(user == User(
            id: refreshedUser.id.uuidString.lowercased(),
            displayName: "Google User",
            email: "google@example.com"
        ))
        var persistedUserStore = CachedUserStore(storage: storage)
        let persistedUser = try persistedUserStore.loadUser()
        #expect(persistedUser == user)
    }

    @Test func currentAccessTokenUsesValidSessionLookupBeforeCachedSessionValue() async throws {
        let sessionUser = makeSupabaseUser(email: "session@example.com")
        let cachedSession = makeSession(user: sessionUser, accessToken: "cached-access-token")
        let validSession = makeSession(user: sessionUser, accessToken: "valid-access-token")
        let client = StubSupabaseAuthClient(
            currentSession: cachedSession,
            sessionResult: .success(validSession)
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let accessToken = await repository.currentAccessToken()

        #expect(accessToken == "valid-access-token")
    }

    @Test func refreshCurrentSessionRefreshesAndPersistsLatestCurrentUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionUser = makeSupabaseUser(email: "session@example.com")
        let refreshedUser = makeSupabaseUser(
            email: "refreshed@example.com",
            metadata: ["full_name": .string("Refreshed User")]
        )
        let refreshedSession = makeSession(user: sessionUser, accessToken: "new-access-token")
        let client = StubSupabaseAuthClient(
            currentSession: refreshedSession,
            currentUser: sessionUser,
            userResult: .success(refreshedUser),
            refreshSessionResult: .success(refreshedSession)
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let result = await repository.refreshCurrentSession()

        #expect(result == .success("new-access-token"))
        var persistedUserStore = CachedUserStore(storage: storage)
        let persistedUser = try persistedUserStore.loadUser()
        #expect(persistedUser == User(
            id: refreshedUser.id.uuidString.lowercased(),
            displayName: "Refreshed User",
            email: "refreshed@example.com"
        ))
    }

    @Test func refreshCurrentSessionFallsBackToSessionUserWhenCurrentUserRefreshFails() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionUser = makeSupabaseUser(
            email: "session@example.com",
            metadata: ["display_name": .string("Session User")]
        )
        let refreshedSession = makeSession(user: sessionUser, accessToken: "new-access-token")
        let client = StubSupabaseAuthClient(
            currentSession: refreshedSession,
            currentUser: sessionUser,
            userResult: .failure(StubFailure(message: "user refresh failed")),
            refreshSessionResult: .success(refreshedSession)
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let result = await repository.refreshCurrentSession()

        #expect(result == .success("new-access-token"))
        var persistedUserStore = CachedUserStore(storage: storage)
        let persistedUser = try persistedUserStore.loadUser()
        #expect(persistedUser == User(
            id: sessionUser.id.uuidString.lowercased(),
            displayName: "Session User",
            email: "session@example.com"
        ))
    }

    @Test func refreshCurrentSessionMissingClientIsTransientFailure() async {
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: nil),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let result = await repository.refreshCurrentSession()

        #expect(result == .transientFailure)
    }

    @Test func classifySessionRefreshFailureMatchesAndroidTerminalCases() {
        #expect(classifySessionRefreshFailure(AuthError.sessionMissing) == .terminalFailure)
        #expect(classifySessionRefreshFailure(StubFailure(message: "No refresh token found in current session")) == .terminalFailure)
        #expect(classifySessionRefreshFailure(StubFailure(message: "No session found")) == .terminalFailure)
    }

    @Test func classifySessionRefreshFailureMatchesAndroidTransientCases() {
        #expect(classifySessionRefreshFailure(URLError(.timedOut)) == .transientFailure)
        #expect(classifySessionRefreshFailure(StubFailure(message: "server unavailable")) == .transientFailure)
    }

    @Test func signOutUsesGlobalScopeAndClearsLocalState() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        try cachedUserStore.saveUser(User(id: "cached-user", displayName: nil, email: "cached@example.com"))

        let keychain = SharedInMemoryKeychainStore()
        try keychain.set(Data("session".utf8), for: SupabaseAuthRepository.sessionStorageKey)
        try keychain.set(Data("verifier".utf8), for: SupabaseAuthRepository.codeVerifierStorageKey)
        let credentialCleaner = StubGoogleCredentialCleaner()
        let client = StubSupabaseAuthClient(currentSession: makeSession(user: makeSupabaseUser(email: "cached@example.com")))
        let clientProvider = StubSupabaseAuthClientProvider(client: client)
        let repository = SupabaseAuthRepository(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: clientProvider,
            sessionStore: SupabaseSessionStore(keychain: keychain),
            googleCredentialCleaner: credentialCleaner
        )

        await repository.signOut()

        #expect(client.signOutScopes == [SignOutScope.global.rawValue])
        #expect(storage.values["user"] == nil)
        #expect(keychain.values[SupabaseAuthRepository.sessionStorageKey] == nil)
        #expect(keychain.values[SupabaseAuthRepository.codeVerifierStorageKey] == nil)
        #expect(credentialCleaner.clearCalls == 1)
        #expect(clientProvider.resetCalls == 1)
    }

    @Test func signOutClearsLocalStateAndCredentialStateWhenRemoteSignOutFails() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        try cachedUserStore.saveUser(User(id: "cached-user", displayName: nil, email: "cached@example.com"))

        let keychain = SharedInMemoryKeychainStore()
        try keychain.set(Data("session".utf8), for: SupabaseAuthRepository.sessionStorageKey)
        let credentialCleaner = StubGoogleCredentialCleaner()
        let client = StubSupabaseAuthClient(
            currentSession: makeSession(user: makeSupabaseUser(email: "cached@example.com")),
            signOutError: StubFailure(message: "remote failed")
        )
        let clientProvider = StubSupabaseAuthClientProvider(client: client)
        let repository = SupabaseAuthRepository(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: clientProvider,
            sessionStore: SupabaseSessionStore(keychain: keychain),
            googleCredentialCleaner: credentialCleaner
        )

        await repository.signOut()

        #expect(client.signOutScopes == [SignOutScope.global.rawValue])
        #expect(storage.values["user"] == nil)
        #expect(keychain.values[SupabaseAuthRepository.sessionStorageKey] == nil)
        #expect(credentialCleaner.clearCalls == 1)
        #expect(clientProvider.resetCalls == 1)
    }

    @Test func clearLocalSessionCanNotifyUnauthorizedListeners() async throws {
        let notifier = UnauthorizedNotifier()
        let keychain = SharedInMemoryKeychainStore()
        try keychain.set(Data("session".utf8), for: SupabaseAuthRepository.sessionStorageKey)
        let provider = StubSupabaseAuthClientProvider(client: StubSupabaseAuthClient(currentSession: nil))
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: notifier,
            clientProvider: provider,
            sessionStore: SupabaseSessionStore(keychain: keychain),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        var notificationCount = 0
        _ = notifier.addListener { notificationCount += 1 }

        await repository.clearLocalSession(notifyUnauthorized: true)

        #expect(notificationCount == 1)
        #expect(provider.resetCalls == 1)
        #expect(keychain.values[SupabaseAuthRepository.sessionStorageKey] == nil)
    }
}

private struct OTPRequest: Equatable {
    let email: String
    let shouldCreateUser: Bool
}

private struct VerifyOTPCall: Equatable {
    let email: String
    let token: String
    let type: EmailOTPType
}

private final class StubSupabaseAuthClientProvider: SupabaseAuthClientProviding {
    let client: StubSupabaseAuthClient?
    private(set) var resetCalls = 0

    init(client: StubSupabaseAuthClient?) {
        self.client = client
    }

    func clientOrNil() throws -> (any SupabaseAuthClienting)? {
        client
    }

    func requireClient() throws -> any SupabaseAuthClienting {
        if let client {
            return client
        }
        throw StubFailure(message: "missing client")
    }

    func reset() {
        resetCalls += 1
    }
}

private final class StubSupabaseAuthClient: SupabaseAuthClienting {
    let currentSession: Supabase.Session?
    let currentUser: Supabase.User?
    let userResult: Result<Supabase.User, Error>
    let verifyOTPResult: Result<AuthResponse, Error>
    let sessionResult: Result<Supabase.Session, Error>
    let idTokenResult: Result<Supabase.Session, Error>
    let refreshSessionResult: Result<Supabase.Session, Error>
    let signOutError: Error?

    private(set) var otpRequests: [OTPRequest] = []
    private(set) var verifyOTPCalls: [VerifyOTPCall] = []
    private(set) var idTokenCredentials: [OpenIDConnectCredentials] = []
    private(set) var signOutScopes: [String] = []

    init(
        currentSession: Supabase.Session?,
        currentUser: Supabase.User? = nil,
        userResult: Result<Supabase.User, Error> = .failure(StubFailure(message: "missing user result")),
        verifyOTPResult: Result<AuthResponse, Error> = .failure(StubFailure(message: "missing otp result")),
        sessionResult: Result<Supabase.Session, Error>? = nil,
        idTokenResult: Result<Supabase.Session, Error>? = nil,
        refreshSessionResult: Result<Supabase.Session, Error>? = nil,
        signOutError: Error? = nil
    ) {
        self.currentSession = currentSession
        self.currentUser = currentUser
        self.userResult = userResult
        self.verifyOTPResult = verifyOTPResult
        let fallbackSession = currentSession ?? makeSession(user: currentUser ?? makeSupabaseUser(email: "fallback@example.com"))
        self.sessionResult = sessionResult ?? .success(fallbackSession)
        self.idTokenResult = idTokenResult ?? .success(fallbackSession)
        self.refreshSessionResult = refreshSessionResult ?? .success(fallbackSession)
        self.signOutError = signOutError
    }

    func session() async throws -> Supabase.Session {
        try sessionResult.get()
    }

    func signInWithOTP(email: String, shouldCreateUser: Bool) async throws {
        otpRequests.append(OTPRequest(email: email, shouldCreateUser: shouldCreateUser))
    }

    func verifyOTP(email: String, token: String, type: EmailOTPType) async throws -> AuthResponse {
        verifyOTPCalls.append(VerifyOTPCall(email: email, token: token, type: type))
        return try verifyOTPResult.get()
    }

    func signInWithIdToken(credentials: OpenIDConnectCredentials) async throws -> Supabase.Session {
        idTokenCredentials.append(credentials)
        return try idTokenResult.get()
    }

    func user(jwt: String?) async throws -> Supabase.User {
        try userResult.get()
    }

    func refreshSession(refreshToken: String?) async throws -> Supabase.Session {
        try refreshSessionResult.get()
    }

    func signOut(scope: SignOutScope) async throws {
        signOutScopes.append(scope.rawValue)
        if let signOutError {
            throw signOutError
        }
    }
}

private final class StubGoogleCredentialCleaner: GoogleCredentialStateCleaning {
    private(set) var clearCalls = 0

    func clearCredentialState() async {
        clearCalls += 1
    }
}

private func makeSupabaseUser(
    email: String?,
    metadata: [String: AnyJSON] = [:]
) -> Supabase.User {
    Supabase.User(
        id: UUID(),
        appMetadata: [:],
        userMetadata: metadata,
        aud: "authenticated",
        email: email,
        createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0)
    )
}

private func makeSession(user: Supabase.User, accessToken: String = "access-token") -> Supabase.Session {
    Supabase.Session(
        accessToken: accessToken,
        tokenType: "bearer",
        expiresIn: 3600,
        expiresAt: Date().addingTimeInterval(3600).timeIntervalSince1970,
        refreshToken: "refresh-token",
        user: user
    )
}
