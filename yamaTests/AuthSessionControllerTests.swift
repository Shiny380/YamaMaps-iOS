import Foundation
import Testing
@testable import yama

@MainActor
struct AuthSessionControllerTests {

    @Test func startupRestoreLoadsSupabaseUserIntoSignedInState() async {
        let user = User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: StubSessionAuthRepository(cachedUser: nil, restoreResult: .authenticated(user))
        )

        #expect(controller.authState == .restoring(cachedUser: nil))

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .healthy) }

        #expect(controller.currentUser == user)
        #expect(controller.authState == .signedIn(sessionHealth: .healthy))
    }

    @Test func startupNoSessionWithCachedUserRequiresReauthentication() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        let cachedUser = User(id: "cached-user", displayName: "Cached", email: "cached@example.com")
        try cachedUserStore.saveUser(cachedUser)

        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: StubSessionAuthRepository(cachedUser: cachedUser, restoreResult: .noSession)
        )

        #expect(controller.currentUser == cachedUser)
        #expect(controller.authState == .signedIn(sessionHealth: .initializing))

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .reauthenticationRequired) }

        #expect(controller.currentUser == cachedUser)
        #expect(controller.authState == .signedIn(sessionHealth: .reauthenticationRequired))
    }

    @Test func restoreRunsOnlyOnce() async {
        let repository = StubSessionAuthRepository(
            cachedUser: nil,
            restoreResult: .authenticated(User(id: "user-1", displayName: nil, email: "user@example.com"))
        )
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: repository
        )

        await controller.restoreSessionIfNeeded()
        await controller.restoreSessionIfNeeded()
        await waitUntil { repository.restoreCalls == 1 }

        #expect(repository.restoreCalls == 1)
    }

    @Test func deferredRestoreTimesOutToCachedUserWithDegradedSession() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        let cachedUser = User(id: "cached-user", displayName: "Cached", email: "cached@example.com")
        try cachedUserStore.saveUser(cachedUser)

        let repository = StubSessionAuthRepository(cachedUser: cachedUser, restoreResult: .deferred)
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: repository,
            restoreTimeoutMilliseconds: 25
        )

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .degraded) }

        #expect(controller.currentUser == cachedUser)
        #expect(controller.authState == .signedIn(sessionHealth: .degraded))
    }

    @Test func restoreRequestTimeoutKeepsCachedUserAvailableOffline() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        let cachedUser = User(id: "cached-user", displayName: "Cached", email: "cached@example.com")
        try cachedUserStore.saveUser(cachedUser)

        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: StubSessionAuthRepository(
                cachedUser: cachedUser,
                restoreResult: .authenticated(cachedUser),
                restoreDelayNanoseconds: 1_000_000_000
            ),
            restoreTimeoutMilliseconds: 25
        )

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .degraded) }

        #expect(controller.currentUser == cachedUser)
        #expect(controller.authState == .signedIn(sessionHealth: .degraded))
    }

    @Test func authStateAuthenticatesBeforeSlowRestoreCompletes() async {
        let user = User(id: "fresh-user", displayName: "Fresh", email: "fresh@example.com")
        let repository = StubSessionAuthRepository(
            cachedUser: nil,
            restoreResult: .deferred,
            restoreDelayNanoseconds: 1_000_000_000
        )
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: repository,
            restoreTimeoutMilliseconds: 250
        )

        await controller.restoreSessionIfNeeded()
        repository.emitSessionState(.authenticated(user))
        await waitUntil { controller.authState == .signedIn(sessionHealth: .healthy) }

        #expect(controller.currentUser == user)
    }

    @Test func deferredRestoreWaitsForRefreshAfterExpiredInitialSession() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        let cachedUser = User(id: "cached-user", displayName: "Cached", email: "cached@example.com")
        try cachedUserStore.saveUser(cachedUser)

        let repository = StubSessionAuthRepository(cachedUser: cachedUser, restoreResult: .deferred)
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: repository,
            restoreTimeoutMilliseconds: 250
        )

        await controller.restoreSessionIfNeeded()
        repository.emitSessionState(.initializing)
        #expect(controller.authState == .signedIn(sessionHealth: .initializing))

        repository.emitSessionState(.authenticated(User(id: "fresh-user", displayName: "Fresh", email: "fresh@example.com")))
        await waitUntil { controller.authState == .signedIn(sessionHealth: .healthy) }

        #expect(controller.currentUser == User(id: "fresh-user", displayName: "Fresh", email: "fresh@example.com"))
        #expect(controller.authState == .signedIn(sessionHealth: .healthy))
    }

    @Test func activeNoSessionKeepsUserAndRequiresReauthentication() async {
        let user = User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")
        let repository = StubSessionAuthRepository(cachedUser: nil, restoreResult: .authenticated(user))
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: repository
        )

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .healthy) }
        repository.emitSessionState(.noSession)
        await waitUntil { controller.authState == .signedIn(sessionHealth: .reauthenticationRequired) }

        #expect(controller.currentUser == user)
        #expect(controller.authState == .signedIn(sessionHealth: .reauthenticationRequired))
    }

    @Test func authSignalsUpdateSessionHealthWithoutDroppingUser() async {
        let notifier = UnauthorizedNotifier()
        let user = User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: notifier,
            authRepository: StubSessionAuthRepository(cachedUser: nil, restoreResult: .authenticated(user))
        )

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .healthy) }
        notifier.emit(.transientFailure)
        #expect(controller.authState == .signedIn(sessionHealth: .degraded))

        notifier.emit(.sessionRecovered)
        #expect(controller.authState == .signedIn(sessionHealth: .healthy))

        notifier.emit(.reauthenticationRequired)
        #expect(controller.authState == .signedIn(sessionHealth: .reauthenticationRequired))
    }

    @Test func unauthorizedNotificationForcesAppShellLogout() async {
        let notifier = UnauthorizedNotifier()
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: notifier,
            authRepository: StubSessionAuthRepository(
                cachedUser: nil,
                restoreResult: .authenticated(User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"))
            )
        )

        await controller.restoreSessionIfNeeded()
        await waitUntil { controller.authState == .signedIn(sessionHealth: .healthy) }
        #expect(controller.authState == .signedIn(sessionHealth: .healthy))

        notifier.notifyUnauthorized()

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)
    }
}

@MainActor
private func waitUntil(
    timeoutNanoseconds: UInt64 = 1_000_000_000,
    pollNanoseconds: UInt64 = 5_000_000,
    _ predicate: @escaping @MainActor () -> Bool
) async {
    let start = DispatchTime.now().uptimeNanoseconds
    while !predicate() {
        if DispatchTime.now().uptimeNanoseconds - start > timeoutNanoseconds {
            Issue.record("Timed out waiting for state")
            return
        }
        try? await Task.sleep(nanoseconds: pollNanoseconds)
    }
}

@MainActor
final class StubSessionAuthRepository: SupabaseAuthing {
    let cachedUserValue: User?
    let restoreResult: SessionRestoreResult
    let restoreDelayNanoseconds: UInt64
    private let stream: AsyncStream<ObservedSessionState>
    private let continuation: AsyncStream<ObservedSessionState>.Continuation

    private(set) var restoreCalls = 0

    init(
        cachedUser: User?,
        restoreResult: SessionRestoreResult,
        restoreDelayNanoseconds: UInt64 = 0
    ) {
        self.cachedUserValue = cachedUser
        self.restoreResult = restoreResult
        self.restoreDelayNanoseconds = restoreDelayNanoseconds
        let pair = AsyncStream<ObservedSessionState>.makeStream()
        self.stream = pair.stream
        self.continuation = pair.continuation
        continuation.yield(.initializing)
    }

    func cachedUser() throws -> User? {
        cachedUserValue
    }

    func restoreSession() async -> SessionRestoreResult {
        restoreCalls += 1
        if restoreDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: restoreDelayNanoseconds)
        }
        return restoreResult
    }

    func requestEmailOtp(email: String) async throws {}

    func verifyEmailOtp(email: String, otpCode: String) async throws -> User {
        throw StubFailure(message: "unused")
    }

    func signInWithGoogle(idToken: String, nonce: String) async throws -> User {
        throw StubFailure(message: "unused")
    }

    func signInWithApple(idToken: String, nonce: String, fullName: AppleFullName?) async throws -> User {
        throw StubFailure(message: "unused")
    }

    func signOut() async {}

    func refreshCurrentSession() async -> SupabaseSessionRefreshResult {
        .transientFailure
    }

    func clearLocalSession(notifyUnauthorized: Bool) async {}

    func currentAccessToken() async -> String? {
        nil
    }

    func authStateChanges() async -> AsyncStream<ObservedSessionState> {
        stream
    }

    func emitAuthSignal(_ signal: AuthSignal) async {}

    func emitSessionState(_ state: ObservedSessionState) {
        continuation.yield(state)
    }
}
