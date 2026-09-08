import Foundation
import Supabase

protocol SupabaseAuthClienting {
    var currentSession: Supabase.Session? { get }
    var currentUser: Supabase.User? { get }
    var authStateChanges: AsyncStream<(event: AuthChangeEvent, session: Supabase.Session?)> { get }

    func session() async throws -> Supabase.Session
    func signInWithOTP(email: String, shouldCreateUser: Bool) async throws
    func verifyOTP(email: String, token: String, type: EmailOTPType) async throws -> AuthResponse
    func signInWithIdToken(credentials: OpenIDConnectCredentials) async throws -> Supabase.Session
    func updateUser(data: [String: AnyJSON]) async throws
    func user(jwt: String?) async throws -> Supabase.User
    func refreshSession(refreshToken: String?) async throws -> Supabase.Session
    func signOut(scope: SignOutScope) async throws
}

protocol SupabaseAuthClientProviding {
    func clientOrNil() throws -> (any SupabaseAuthClienting)?
    func requireClient() throws -> any SupabaseAuthClienting
    func reset()
}

struct LiveSupabaseAuthClientProvider: SupabaseAuthClientProviding {
    private let provider: SupabaseClientProvider

    init(provider: SupabaseClientProvider = .shared) {
        self.provider = provider
    }

    func clientOrNil() throws -> (any SupabaseAuthClienting)? {
        guard let client = try provider.clientOrNil() else {
            return nil
        }
        return SupabaseAuthClientAdapter(client: client)
    }

    func requireClient() throws -> any SupabaseAuthClienting {
        SupabaseAuthClientAdapter(client: try provider.requireClient())
    }

    func reset() {
        provider.reset()
    }
}

private struct SupabaseAuthClientAdapter: SupabaseAuthClienting {
    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    var currentSession: Supabase.Session? {
        client.auth.currentSession
    }

    var currentUser: Supabase.User? {
        client.auth.currentUser
    }

    var authStateChanges: AsyncStream<(event: AuthChangeEvent, session: Supabase.Session?)> {
        client.auth.authStateChanges
    }

    func session() async throws -> Supabase.Session {
        try await client.auth.session
    }

    func signInWithOTP(email: String, shouldCreateUser: Bool) async throws {
        try await client.auth.signInWithOTP(email: email, shouldCreateUser: shouldCreateUser)
    }

    func verifyOTP(email: String, token: String, type: EmailOTPType) async throws -> AuthResponse {
        try await client.auth.verifyOTP(email: email, token: token, type: type)
    }

    func signInWithIdToken(credentials: OpenIDConnectCredentials) async throws -> Supabase.Session {
        try await client.auth.signInWithIdToken(credentials: credentials)
    }

    func updateUser(data: [String: AnyJSON]) async throws {
        _ = try await client.auth.update(user: UserAttributes(data: data))
    }

    func user(jwt: String?) async throws -> Supabase.User {
        try await client.auth.user(jwt: jwt)
    }

    func refreshSession(refreshToken: String?) async throws -> Supabase.Session {
        try await client.auth.refreshSession(refreshToken: refreshToken)
    }

    func signOut(scope: SignOutScope) async throws {
        try await client.auth.signOut(scope: scope)
    }
}

enum SupabaseAuthRepositoryError: Error, Equatable {
    case missingUser
    case emailOTPVerifiedWithoutSession
}

extension SupabaseAuthRepositoryError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .missingUser:
            "Missing authenticated user"
        case .emailOTPVerifiedWithoutSession:
            "Email code verified but no session was returned"
        }
    }
}

enum SupabaseSessionRefreshResult: Equatable, Sendable {
    case success(String)
    case transientFailure
    case terminalFailure
}

enum SessionRestoreResult: Equatable, Sendable {
    case authenticated(User)
    case noSession
    case deferred
}

enum AuthSignal: Equatable, Sendable {
    case sessionRecovered
    case transientFailure
    case reauthenticationRequired
    case unauthorized
}

enum ObservedSessionState: Equatable, Sendable {
    case initializing
    case authenticated(User)
    case noSession
}

protocol SupabaseAuthing {
    func cachedUser() throws -> User?
    func restoreSession() async -> SessionRestoreResult
    func requestEmailOtp(email: String) async throws
    func verifyEmailOtp(email: String, otpCode: String) async throws -> User
    func signInWithGoogle(idToken: String, nonce: String) async throws -> User
    func signInWithApple(idToken: String, nonce: String, fullName: AppleFullName?) async throws -> User
    func signOut() async
    func refreshCurrentSession() async -> SupabaseSessionRefreshResult
    func clearLocalSession(notifyUnauthorized: Bool) async
    func currentAccessToken() async -> String?
    func authStateChanges() async -> AsyncStream<ObservedSessionState>
    func emitAuthSignal(_ signal: AuthSignal) async
}

final class SupabaseAuthRepository: SupabaseAuthing {
    static let sessionStorageKey = "supabase.auth.token"
    static let codeVerifierStorageKey = "\(sessionStorageKey)-code-verifier"

    private var cachedUserStore: CachedUserStore
    private let unauthorizedNotifier: UnauthorizedNotifier
    private let clientProvider: any SupabaseAuthClientProviding
    private let sessionStore: any AuthLocalStorage & AuthSessionStorageInspecting
    private let googleCredentialCleaner: any GoogleCredentialStateCleaning

    init(
        cachedUserStore: CachedUserStore = CachedUserStore(),
        unauthorizedNotifier: UnauthorizedNotifier,
        clientProvider: any SupabaseAuthClientProviding = LiveSupabaseAuthClientProvider(),
        sessionStore: any AuthLocalStorage & AuthSessionStorageInspecting = SupabaseSessionStore(),
        googleCredentialCleaner: any GoogleCredentialStateCleaning = GoogleSignInService()
    ) {
        self.cachedUserStore = cachedUserStore
        self.unauthorizedNotifier = unauthorizedNotifier
        self.clientProvider = clientProvider
        self.sessionStore = sessionStore
        self.googleCredentialCleaner = googleCredentialCleaner
    }

    func cachedUser() throws -> User? {
        try cachedUserStore.loadUser()
    }

    func restoreSession() async -> SessionRestoreResult {
        do {
            guard let client = try clientProvider.clientOrNil() else {
                return .noSession
            }

            let hasPersistedSession = try sessionStore.contains(key: Self.sessionStorageKey)
            let resolvedSession = (try? await client.session()) ?? client.currentSession

            guard let resolvedSession, !resolvedSession.isExpired else {
                return hasPersistedSession ? .deferred : .noSession
            }

            if let user = await refreshCurrentUser(using: client) {
                return .authenticated(user)
            }

            return hasPersistedSession ? .deferred : .noSession
        } catch {
            let hasPersistedSession = (try? sessionStore.contains(key: Self.sessionStorageKey)) ?? false
            return hasPersistedSession ? .deferred : .noSession
        }
    }

    func requestEmailOtp(email: String) async throws {
        let client = try clientProvider.requireClient()
        try await client.signInWithOTP(email: email, shouldCreateUser: true)
    }

    func verifyEmailOtp(email: String, otpCode: String) async throws -> User {
        let client = try clientProvider.requireClient()
        let response = try await client.verifyOTP(email: email, token: otpCode, type: .email)
        guard let session = response.session else {
            throw SupabaseAuthRepositoryError.emailOTPVerifiedWithoutSession
        }
        return try persistUser(mapSupabaseUser(session.user, fallbackEmail: email))
    }

    func signInWithGoogle(idToken: String, nonce: String) async throws -> User {
        try await signInWithIDToken(provider: .google, idToken: idToken, nonce: nonce)
    }

    func signInWithApple(idToken: String, nonce: String, fullName: AppleFullName?) async throws -> User {
        let client = try clientProvider.requireClient()
        _ = try await client.signInWithIdToken(
            credentials: OpenIDConnectCredentials(
                provider: .apple,
                idToken: idToken,
                nonce: nonce
            )
        )

        if let fullName, let metadata = fullName.metadata {
            // Profile data must not turn successful authentication into a failed login.
            try? await client.updateUser(data: metadata)
        }

        return try await resolvedSignedInUser(using: client)
    }

    func signOut() async {
        if let client = try? clientProvider.clientOrNil() {
            try? await client.signOut(scope: .global)
        }
        await googleCredentialCleaner.clearCredentialState()
        await clearLocalSession(notifyUnauthorized: false)
    }

    func refreshCurrentSession() async -> SupabaseSessionRefreshResult {
        do {
            guard let client = try clientProvider.clientOrNil() else {
                return .transientFailure
            }
            let session = try await client.refreshSession(refreshToken: nil)
            if await refreshCurrentUser(using: client) == nil {
                _ = try? persistUser(mapSupabaseUser(session.user))
            }
            guard !session.accessToken.isEmpty else {
                return .terminalFailure
            }
            return .success(session.accessToken)
        } catch {
            return classifySessionRefreshFailure(error)
        }
    }

    func clearLocalSession(notifyUnauthorized: Bool) async {
        do {
            try sessionStore.remove(key: Self.sessionStorageKey)
            try sessionStore.remove(key: Self.codeVerifierStorageKey)
        } catch {
            // Best-effort local cleanup only.
        }
        clientProvider.reset()
        cachedUserStore.clear()

        guard notifyUnauthorized else { return }
        await MainActor.run {
            unauthorizedNotifier.notifyUnauthorized()
        }
    }

    func currentAccessToken() async -> String? {
        guard let client = try? clientProvider.clientOrNil() else {
            return nil
        }
        if let accessToken = try? await client.session().accessToken, !accessToken.isEmpty {
            return accessToken
        }
        return client.currentSession?.accessToken
    }

    func authStateChanges() async -> AsyncStream<ObservedSessionState> {
        guard let client = try? clientProvider.clientOrNil() else {
            return AsyncStream { continuation in
                continuation.yield(.noSession)
                continuation.finish()
            }
        }

        return AsyncStream { continuation in
            let task = Task {
                for await change in client.authStateChanges {
                    continuation.yield(mapObservedSessionState(change))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func emitAuthSignal(_ signal: AuthSignal) async {
        await MainActor.run {
            unauthorizedNotifier.emit(signal)
        }
    }

    private func signInWithIDToken(
        provider: OpenIDConnectCredentials.Provider,
        idToken: String,
        nonce: String
    ) async throws -> User {
        let client = try clientProvider.requireClient()
        _ = try await client.signInWithIdToken(
            credentials: OpenIDConnectCredentials(
                provider: provider,
                idToken: idToken,
                nonce: nonce
            )
        )
        return try await resolvedSignedInUser(using: client)
    }

    private func resolvedSignedInUser(using client: any SupabaseAuthClienting) async throws -> User {
        if let user = await refreshCurrentUser(using: client) {
            return user
        }

        guard let fallbackUser = client.currentUser ?? client.currentSession?.user else {
            throw SupabaseAuthRepositoryError.missingUser
        }
        return try persistUser(mapSupabaseUser(fallbackUser))
    }

    private func refreshCurrentUser(using client: any SupabaseAuthClienting) async -> User? {
        do {
            return try persistUser(mapSupabaseUser(try await client.user(jwt: nil)))
        } catch {
            guard let fallbackUser = client.currentUser ?? client.currentSession?.user else {
                return nil
            }
            return try? persistUser(mapSupabaseUser(fallbackUser))
        }
    }

    private func persistUser(_ user: User) throws -> User {
        try cachedUserStore.saveUser(user)
        return user
    }
}

func mapObservedSessionState(_ change: (event: AuthChangeEvent, session: Supabase.Session?)) -> ObservedSessionState {
    switch change.event {
    case .initialSession:
        guard let session = change.session else {
            return .noSession
        }
        return session.isExpired ? .initializing : .authenticated(mapSupabaseUser(session.user))
    case .signedIn, .tokenRefreshed, .userUpdated, .passwordRecovery, .mfaChallengeVerified:
        guard let session = change.session else {
            return .initializing
        }
        return session.isExpired ? .initializing : .authenticated(mapSupabaseUser(session.user))
    case .signedOut, .userDeleted:
        return .noSession
    }
}

func classifySessionRefreshFailure(_ error: Error) -> SupabaseSessionRefreshResult {
    if let authError = error as? AuthError {
        switch authError {
        case .sessionMissing:
            return .terminalFailure
        case .api(_, _, _, let response) where [400, 401, 403, 404].contains(response.statusCode):
            return .terminalFailure
        default:
            return .transientFailure
        }
    }

    if error is URLError {
        return .transientFailure
    }

    let message = error.localizedDescription
    if message.contains("No refresh token found") || message.contains("No session found") {
        return .terminalFailure
    }

    return .transientFailure
}

func mapSupabaseUser(_ user: Supabase.User?, fallbackEmail: String? = nil) -> User {
    let resolvedEmail = user?.email?.trimmedNonEmpty ?? fallbackEmail?.trimmedNonEmpty
    return User(
        id: user?.id.uuidString.lowercased().trimmedNonEmpty ?? resolvedEmail ?? "",
        displayName: user.resolveDisplayName(),
        email: resolvedEmail
    )
}

private extension Supabase.User? {
    func resolveDisplayName() -> String? {
        guard let userMetadata = self?.userMetadata else {
            return nil
        }

        return userMetadata["full_name"]?.stringValue?.trimmedNonEmpty
            ?? userMetadata["name"]?.stringValue?.trimmedNonEmpty
            ?? userMetadata["display_name"]?.stringValue?.trimmedNonEmpty
            ?? userMetadata["displayName"]?.stringValue?.trimmedNonEmpty
    }
}

private extension AppleFullName {
    var metadata: [String: AnyJSON]? {
        var values: [String: AnyJSON] = [:]
        if let fullName {
            values["full_name"] = .string(fullName)
        }
        if let givenName = givenName?.trimmedNonEmpty {
            values["given_name"] = .string(givenName)
        }
        if let familyName = familyName?.trimmedNonEmpty {
            values["family_name"] = .string(familyName)
        }
        return values.isEmpty ? nil : values
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
