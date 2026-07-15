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
            authRepository: StubSessionAuthRepository(restoreResult: user)
        )

        #expect(controller.authState == .restoring)

        await controller.restoreSessionIfNeeded()

        #expect(controller.currentUser == user)
        #expect(controller.authState == .signedIn)
    }

    @Test func failedStartupRestoreFallsBackToSignedOutAndClearsCachedUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        try cachedUserStore.saveUser(User(id: "cached-user", displayName: "Cached", email: "cached@example.com"))

        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: StubSessionAuthRepository(restoreResult: nil)
        )

        await controller.restoreSessionIfNeeded()

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)

        var reloadedStore = CachedUserStore(storage: storage)
        #expect(try reloadedStore.loadUser() == nil)
    }

    @Test func restoreRunsOnlyOnce() async {
        let repository = StubSessionAuthRepository(
            restoreResult: User(id: "user-1", displayName: nil, email: "user@example.com")
        )
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: repository
        )

        await controller.restoreSessionIfNeeded()
        await controller.restoreSessionIfNeeded()

        #expect(repository.restoreCalls == 1)
    }

    @Test func signOutClearsCachedUserEvenWhenRepositoryDoesNotTouchStorage() async throws {
        let storage = SharedInMemoryKeyValueStore()
        var cachedUserStore = CachedUserStore(storage: storage)
        try cachedUserStore.saveUser(User(id: "cached-user", displayName: "Cached", email: "cached@example.com"))
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: StubSessionAuthRepository(restoreResult: nil)
        )
        controller.restoreCachedUserState()

        await controller.signOut()

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)

        var reloadedStore = CachedUserStore(storage: storage)
        #expect(try reloadedStore.loadUser() == nil)
    }

    @Test func unauthorizedNotificationForcesAppShellLogout() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let notifier = UnauthorizedNotifier()
        let controller = AuthSessionController(
            cachedUserStore: CachedUserStore(storage: storage),
            unauthorizedNotifier: notifier,
            authRepository: StubSessionAuthRepository(
                restoreResult: User(id: "user-1", displayName: "Taylor", email: "taylor@example.com")
            )
        )

        await controller.restoreSessionIfNeeded()
        #expect(controller.authState == .signedIn)

        notifier.notifyUnauthorized()

        #expect(controller.currentUser == nil)
        #expect(controller.authState == .signedOut)

        var reloadedStore = CachedUserStore(storage: storage)
        #expect(try reloadedStore.loadUser() == nil)
    }
}

@MainActor
final class StubSessionAuthRepository: SupabaseAuthing {
    let restoreResult: User?
    private(set) var restoreCalls = 0

    init(restoreResult: User?) {
        self.restoreResult = restoreResult
    }

    func restoreSession() async -> User? {
        restoreCalls += 1
        return restoreResult
    }

    func requestEmailOtp(email: String) async throws {}

    func verifyEmailOtp(email: String, otpCode: String) async throws -> User {
        throw StubFailure(message: "unused")
    }

    func signInWithGoogle(idToken: String, nonce: String) async throws -> User {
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
}
