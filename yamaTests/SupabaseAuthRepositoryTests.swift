import Foundation
import Supabase
import Testing
@testable import yama

@MainActor
struct SupabaseAuthRepositoryTests {

    @Test func restoreSessionReturnsNoSessionWhenNoSupabaseSessionExists() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        try cachedUserStore.saveUser(User(id: "cached-user", displayName: "Cached", email: "cached@example.com"))

        let repository = SupabaseAuthRepository(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: StubSupabaseAuthClient(currentSession: nil)),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let restored = await repository.restoreSession()

        #expect(restored == .noSession)
        var persistedUserStore = CachedUserStore(storage: storage)
        #expect(try persistedUserStore.loadUser()?.email == "cached@example.com")
    }

    @Test func restoreSessionReturnsDeferredWhenPersistedSessionExistsWithoutActiveSession() async throws {
        let keychain = SharedInMemoryKeychainStore()
        try keychain.set(Data("session".utf8), for: SupabaseAuthRepository.sessionStorageKey)
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: StubSupabaseAuthClient(currentSession: nil)),
            sessionStore: SupabaseSessionStore(keychain: keychain),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let restored = await repository.restoreSession()

        #expect(restored == .deferred)
    }

    @Test func restoreSessionReturnsDeferredWhenOnlyExpiredStoredSessionExists() async throws {
        let keychain = SharedInMemoryKeychainStore()
        try keychain.set(Data("session".utf8), for: SupabaseAuthRepository.sessionStorageKey)
        let expiredUser = makeSupabaseUser(email: "expired@example.com")
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(
                client: StubSupabaseAuthClient(
                    currentSession: makeSession(user: expiredUser, expiresInSeconds: -60),
                    sessionResult: .failure(StubFailure(message: "refresh failed"))
                )
            ),
            sessionStore: SupabaseSessionStore(keychain: keychain),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let restored = await repository.restoreSession()

        #expect(restored == .deferred)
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

        let restored = await repository.restoreSession()

        #expect(restored == .authenticated(User(
            id: refreshedUser.id.uuidString.lowercased(),
            displayName: "Taylor Lane",
            email: "new@example.com"
        )))
        var persistedUserStore = CachedUserStore(storage: storage)
        #expect(try persistedUserStore.loadUser()?.email == "new@example.com")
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
        #expect(user.email == "user@example.com")
        var persistedUserStore = CachedUserStore(storage: storage)
        #expect(try persistedUserStore.loadUser() == user)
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
        #expect(user.displayName == "Google User")
        var persistedUserStore = CachedUserStore(storage: storage)
        #expect(try persistedUserStore.loadUser() == user)
    }

    @Test func signInWithApplePassesNonceAndSavesFirstAuthorizationName() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionUser = makeSupabaseUser(email: "session@example.com")
        let refreshedUser = makeSupabaseUser(
            email: "apple@example.com",
            metadata: ["full_name": .string("Taylor Lane")]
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

        let user = try await repository.signInWithApple(
            idToken: "apple-token",
            nonce: "nonce-123",
            fullName: AppleFullName(givenName: "Taylor", familyName: "Lane")
        )

        #expect(client.idTokenCredentials == [
            OpenIDConnectCredentials(provider: .apple, idToken: "apple-token", nonce: "nonce-123")
        ])
        #expect(client.userUpdateData == [[
            "full_name": .string("Taylor Lane"),
            "given_name": .string("Taylor"),
            "family_name": .string("Lane")
        ]])
        #expect(user == User(
            id: refreshedUser.id.uuidString.lowercased(),
            displayName: "Taylor Lane",
            email: "apple@example.com"
        ))
    }

    @Test func signInWithAppleDoesNotSaveBlankName() async throws {
        let sessionUser = makeSupabaseUser(email: "session@example.com")
        let client = StubSupabaseAuthClient(
            currentSession: makeSession(user: sessionUser),
            currentUser: sessionUser,
            userResult: .success(sessionUser)
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        _ = try await repository.signInWithApple(
            idToken: "apple-token",
            nonce: "nonce-123",
            fullName: nil
        )

        #expect(client.userUpdateData.isEmpty)
    }

    @Test func signInWithAppleSucceedsWhenNameUpdateFails() async throws {
        let sessionUser = makeSupabaseUser(email: "apple@example.com")
        let client = StubSupabaseAuthClient(
            currentSession: makeSession(user: sessionUser),
            currentUser: sessionUser,
            userResult: .success(sessionUser),
            updateUserResult: .failure(StubFailure(message: "profile update failed"))
        )
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(client: client),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let user = try await repository.signInWithApple(
            idToken: "apple-token",
            nonce: "nonce-123",
            fullName: AppleFullName(givenName: "Taylor", familyName: "Lane")
        )

        #expect(user.email == "apple@example.com")
        #expect(client.userUpdateData.count == 1)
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
        #expect(try persistedUserStore.loadUser()?.email == "refreshed@example.com")
    }

    @Test func classifySessionRefreshFailureMatchesAndroidCases() {
        #expect(classifySessionRefreshFailure(AuthError.sessionMissing) == .terminalFailure)
        #expect(classifySessionRefreshFailure(StubFailure(message: "No refresh token found in current session")) == .terminalFailure)
        #expect(classifySessionRefreshFailure(StubFailure(message: "No session found")) == .terminalFailure)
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

    @Test func authStateChangesMapsSupabaseEvents() async {
        let user = makeSupabaseUser(email: "stream@example.com")
        let stream = AsyncStream<(event: AuthChangeEvent, session: Supabase.Session?)> { continuation in
            continuation.yield((.initialSession, nil))
            continuation.yield((.tokenRefreshed, makeSession(user: user)))
            continuation.finish()
        }
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(
                client: StubSupabaseAuthClient(currentSession: nil, authStateStream: stream)
            ),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let observed = await collect(await repository.authStateChanges(), limit: 2)

        #expect(observed.count == 2)
        #expect(observed[0] == ObservedSessionState.noSession)
        #expect(observed[1] == ObservedSessionState.authenticated(User(
            id: user.id.uuidString.lowercased(),
            displayName: nil,
            email: "stream@example.com"
        )))
    }

    @Test func authStateChangesTreatsExpiredInitialSessionAsInitializingUntilRefreshCompletes() async {
        let user = makeSupabaseUser(email: "expired@example.com")
        let stream = AsyncStream<(event: AuthChangeEvent, session: Supabase.Session?)> { continuation in
            continuation.yield((.initialSession, makeSession(user: user, expiresInSeconds: -60)))
            continuation.yield((.tokenRefreshed, makeSession(user: user, expiresInSeconds: 3600)))
            continuation.finish()
        }
        let repository = SupabaseAuthRepository(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            clientProvider: StubSupabaseAuthClientProvider(
                client: StubSupabaseAuthClient(currentSession: nil, authStateStream: stream)
            ),
            sessionStore: SupabaseSessionStore(keychain: SharedInMemoryKeychainStore()),
            googleCredentialCleaner: StubGoogleCredentialCleaner()
        )

        let observed = await collect(await repository.authStateChanges(), limit: 2)

        #expect(observed.count == 2)
        #expect(observed[0] == .initializing)
        #expect(observed[1] == .authenticated(User(
            id: user.id.uuidString.lowercased(),
            displayName: nil,
            email: "expired@example.com"
        )))
    }
}

private func collect<T: Sendable>(
    _ stream: AsyncStream<T>,
    limit: Int
) async -> [T] {
    var values: [T] = []
    for await value in stream {
        values.append(value)
        if values.count == limit {
            break
        }
    }
    return values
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
    let updateUserResult: Result<Void, Error>
    let refreshSessionResult: Result<Supabase.Session, Error>
    let signOutError: Error?
    let authStateChanges: AsyncStream<(event: AuthChangeEvent, session: Supabase.Session?)>

    private(set) var otpRequests: [OTPRequest] = []
    private(set) var verifyOTPCalls: [VerifyOTPCall] = []
    private(set) var idTokenCredentials: [OpenIDConnectCredentials] = []
    private(set) var userUpdateData: [[String: AnyJSON]] = []
    private(set) var signOutScopes: [String] = []

    init(
        currentSession: Supabase.Session?,
        currentUser: Supabase.User? = nil,
        userResult: Result<Supabase.User, Error> = .failure(StubFailure(message: "missing user result")),
        verifyOTPResult: Result<AuthResponse, Error> = .failure(StubFailure(message: "missing otp result")),
        sessionResult: Result<Supabase.Session, Error>? = nil,
        idTokenResult: Result<Supabase.Session, Error>? = nil,
        updateUserResult: Result<Void, Error> = .success(()),
        refreshSessionResult: Result<Supabase.Session, Error>? = nil,
        signOutError: Error? = nil,
        authStateStream: AsyncStream<(event: AuthChangeEvent, session: Supabase.Session?)>? = nil
    ) {
        self.currentSession = currentSession
        self.currentUser = currentUser
        self.userResult = userResult
        self.verifyOTPResult = verifyOTPResult
        let fallbackSession = currentSession ?? makeSession(user: currentUser ?? makeSupabaseUser(email: "fallback@example.com"))
        self.sessionResult = sessionResult ?? .success(fallbackSession)
        self.idTokenResult = idTokenResult ?? .success(fallbackSession)
        self.updateUserResult = updateUserResult
        self.refreshSessionResult = refreshSessionResult ?? .success(fallbackSession)
        self.signOutError = signOutError
        self.authStateChanges = authStateStream ?? AsyncStream { continuation in
            continuation.yield((.initialSession, currentSession))
            continuation.finish()
        }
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

    func updateUser(data: [String: AnyJSON]) async throws {
        userUpdateData.append(data)
        try updateUserResult.get()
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

private func makeSession(
    user: Supabase.User,
    accessToken: String = "access-token",
    expiresInSeconds: TimeInterval = 3600
) -> Supabase.Session {
    Supabase.Session(
        accessToken: accessToken,
        tokenType: "bearer",
        expiresIn: max(0, expiresInSeconds),
        expiresAt: Date().addingTimeInterval(expiresInSeconds).timeIntervalSince1970,
        refreshToken: "refresh-token",
        user: user
    )
}
