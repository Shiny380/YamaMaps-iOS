import Foundation
import Observation

@MainActor
@Observable
final class AuthSessionController {
    private var cachedUserStore: CachedUserStore
    private let authRepository: any SupabaseAuthing
    let unauthorizedNotifier: UnauthorizedNotifier
    private var unauthorizedListenerID: UUID?
    private var hasRestoredSession = false

    private(set) var currentUser: User?
    private(set) var authState: AuthState = .restoring

    init(
        cachedUserStore: CachedUserStore,
        unauthorizedNotifier: UnauthorizedNotifier,
        authRepository: (any SupabaseAuthing)? = nil
    ) {
        self.cachedUserStore = cachedUserStore
        self.unauthorizedNotifier = unauthorizedNotifier
        self.authRepository = authRepository ?? SupabaseAuthRepository(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: unauthorizedNotifier
        )
        unauthorizedListenerID = unauthorizedNotifier.addListener { [weak self] in
            self?.handleUnauthorizedSession()
        }
    }

    convenience init(cachedUserStore: CachedUserStore) {
        self.init(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: nil
        )
    }

    convenience init() {
        self.init(cachedUserStore: CachedUserStore())
    }

    var isRestoringSession: Bool {
        authState == .restoring
    }

    func restoreSessionIfNeeded() async {
        guard !hasRestoredSession else { return }
        hasRestoredSession = true
        authState = .restoring

        if let user = await authRepository.restoreSession() {
            currentUser = user
            authState = .signedIn
        } else {
            completeLocalSignOut()
        }
    }

    func restoreCachedUserState() {
        do {
            let user = try cachedUserStore.loadUser()
            currentUser = user
            authState = user == nil ? .signedOut : .signedIn
        } catch {
            currentUser = nil
            authState = .signedOut
        }
    }

    func beginSignIn(method: AuthSignInMethod?) {
        authState = .signingIn(method: method)
    }

    func failSignIn(message: String) {
        authState = .failed(message: message, previousState: .signingIn)
    }

    func awaitOtpVerification() {
        currentUser = nil
        authState = .signedOut
    }

    func completeSignIn(user: User) throws {
        try cachedUserStore.saveUser(user)
        currentUser = user
        authState = .signedIn
    }

    func completeLocalSignOut() {
        cachedUserStore.clear()
        currentUser = nil
        authState = .signedOut
    }

    func signOut() async {
        authState = .loggingOut
        await authRepository.signOut()
        completeLocalSignOut()
    }

    func handleUnauthorizedSession() {
        completeLocalSignOut()
    }
}
