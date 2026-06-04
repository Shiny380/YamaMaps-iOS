import Foundation
import Observation

@MainActor
@Observable
final class AuthSessionController {
    private var cachedUserStore: CachedUserStore
    let unauthorizedNotifier: UnauthorizedNotifier
    private var unauthorizedListenerID: UUID?

    private(set) var currentUser: User?
    private(set) var authState: AuthState = .signedOut

    init(
        cachedUserStore: CachedUserStore,
        unauthorizedNotifier: UnauthorizedNotifier
    ) {
        self.cachedUserStore = cachedUserStore
        self.unauthorizedNotifier = unauthorizedNotifier
        unauthorizedListenerID = unauthorizedNotifier.addListener { [weak self] in
            self?.handleUnauthorizedSession()
        }
        restoreCachedUser()
    }

    convenience init(cachedUserStore: CachedUserStore) {
        self.init(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier()
        )
    }

    convenience init() {
        self.init(cachedUserStore: CachedUserStore())
    }


    func restoreCachedUser() {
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

    func handleUnauthorizedSession() {
        completeLocalSignOut()
    }
}
