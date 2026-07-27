import Foundation
import Observation

@MainActor
@Observable
final class AuthSessionController {
    private enum StartupPhase {
        case bootstrapping
        case active
    }

    private let restoreTimeoutMilliseconds: Int
    private var cachedUserStore: CachedUserStore
    private let authRepository: any SupabaseAuthing
    let unauthorizedNotifier: UnauthorizedNotifier
    private var unauthorizedListenerID: UUID?
    private var authSignalListenerID: UUID?
    private var authStateObservationTask: Task<Void, Never>?
    private var restoreTimeoutTask: Task<Void, Never>?
    private var startupPhase: StartupPhase = .bootstrapping
    private var latestObservedState: ObservedSessionState = .initializing
    private var hasRestoreCompleted = false
    private var hasRestoredSession = false

    private(set) var currentUser: User?
    private(set) var authState: AuthState = .restoring(cachedUser: nil)

    init(
        cachedUserStore: CachedUserStore,
        unauthorizedNotifier: UnauthorizedNotifier,
        authRepository: (any SupabaseAuthing)? = nil,
        restoreTimeoutMilliseconds: Int = 1_500
    ) {
        self.restoreTimeoutMilliseconds = restoreTimeoutMilliseconds
        self.cachedUserStore = cachedUserStore
        self.unauthorizedNotifier = unauthorizedNotifier
        self.authRepository = authRepository ?? SupabaseAuthRepository(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: unauthorizedNotifier
        )
        unauthorizedListenerID = unauthorizedNotifier.addListener { [weak self] in
            self?.completeLocalSignOut()
        }
        authSignalListenerID = unauthorizedNotifier.addSignalListener { [weak self] signal in
            self?.applyAuthSignal(signal)
        }
        startObservingAuthState()
    }

    convenience init(cachedUserStore: CachedUserStore) {
        self.init(
            cachedUserStore: cachedUserStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            authRepository: nil,
            restoreTimeoutMilliseconds: 1_500
        )
    }

    convenience init() {
        self.init(cachedUserStore: CachedUserStore())
    }

    var isRestoringSession: Bool {
        if case .restoring = authState {
            return true
        }
        return false
    }

    func restoreSessionIfNeeded() async {
        guard !hasRestoredSession else { return }
        hasRestoredSession = true
        startupPhase = .bootstrapping
        hasRestoreCompleted = false

        let cachedUser = loadCachedUser()
        currentUser = cachedUser
        authState = .restoring(cachedUser: cachedUser, sessionHealth: .initializing)

        handleRestoreResult(await authRepository.restoreSession())
    }

    func restoreCachedUserState() {
        let user = loadCachedUser()
        currentUser = user
        authState = user == nil ? .signedOut : .signedIn(sessionHealth: .healthy)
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
        publishAuthenticated(user, sessionHealth: .healthy)
    }

    func completeLocalSignOut() {
        cancelRestoreTimeout()
        cachedUserStore.clear()
        currentUser = nil
        startupPhase = .active
        authState = .signedOut
    }

    func signOut() async {
        cancelRestoreTimeout()
        authState = .loggingOut
        await authRepository.signOut()
        completeLocalSignOut()
    }

    func handleUnauthorizedSession() {
        completeLocalSignOut()
    }

    private func startObservingAuthState() {
        authStateObservationTask?.cancel()
        authStateObservationTask = Task { [weak self] in
            guard let self else { return }
            let stream = await authRepository.authStateChanges()
            for await observedState in stream {
                await MainActor.run {
                    self.latestObservedState = observedState
                    switch self.startupPhase {
                    case .bootstrapping:
                        if self.hasRestoreCompleted {
                            self.applyBootstrappingSessionState(observedState)
                        }
                    case .active:
                        self.applyActiveSessionState(observedState)
                    }
                }
            }
        }
    }

    private func handleRestoreResult(_ result: SessionRestoreResult) {
        hasRestoreCompleted = true
        switch result {
        case .authenticated(let user):
            publishAuthenticated(user, sessionHealth: .healthy)
        case .noSession:
            publishLocalReauthRequiredOrSignedOut()
        case .deferred:
            handleDeferredRestore()
        }
    }

    private func handleDeferredRestore() {
        switch latestObservedState {
        case .authenticated(let user):
            publishAuthenticated(user, sessionHealth: .healthy)
        case .noSession:
            publishLocalReauthRequiredOrSignedOut()
        case .initializing:
            scheduleRestoreTimeout()
        }
    }

    private func applyBootstrappingSessionState(_ observedState: ObservedSessionState) {
        switch observedState {
        case .authenticated(let user):
            publishAuthenticated(user, sessionHealth: .healthy)
        case .noSession:
            publishLocalReauthRequiredOrSignedOut()
        case .initializing:
            break
        }
    }

    private func applyActiveSessionState(_ observedState: ObservedSessionState) {
        switch observedState {
        case .authenticated(let user):
            publishAuthenticated(user, sessionHealth: .healthy)
        case .noSession:
            if let currentUser {
                publishAuthenticated(currentUser, sessionHealth: .reauthenticationRequired)
            } else {
                publishSignedOut()
            }
        case .initializing:
            break
        }
    }

    private func applyAuthSignal(_ signal: AuthSignal) {
        guard let currentUser else {
            if signal == .unauthorized {
                completeLocalSignOut()
            }
            return
        }

        switch signal {
        case .sessionRecovered:
            publishAuthenticated(currentUser, sessionHealth: .healthy)
        case .transientFailure:
            publishAuthenticated(currentUser, sessionHealth: .degraded)
        case .reauthenticationRequired:
            publishAuthenticated(currentUser, sessionHealth: .reauthenticationRequired)
        case .unauthorized:
            completeLocalSignOut()
        }
    }

    private func scheduleRestoreTimeout() {
        cancelRestoreTimeout()
        restoreTimeoutTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: .milliseconds(self.restoreTimeoutMilliseconds))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.handleRestoreTimeout()
            }
        }
    }

    private func handleRestoreTimeout() {
        guard startupPhase == .bootstrapping else { return }
        publishLocalReauthRequiredOrSignedOut()
    }

    private func publishLocalReauthRequiredOrSignedOut() {
        if let currentUser {
            publishAuthenticated(currentUser, sessionHealth: .reauthenticationRequired)
        } else {
            publishSignedOut()
        }
    }

    private func publishAuthenticated(_ user: User, sessionHealth: AuthSessionHealth) {
        cancelRestoreTimeout()
        currentUser = user
        startupPhase = .active
        authState = .signedIn(sessionHealth: sessionHealth)
    }

    private func publishSignedOut() {
        cancelRestoreTimeout()
        currentUser = nil
        startupPhase = .active
        authState = .signedOut
    }

    private func cancelRestoreTimeout() {
        restoreTimeoutTask?.cancel()
        restoreTimeoutTask = nil
    }

    private func loadCachedUser() -> User? {
        try? authRepository.cachedUser()
    }
}
