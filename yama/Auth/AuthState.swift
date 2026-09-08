import Foundation

enum AuthSignInMethod: String, Equatable, Sendable {
    case apple
    case google
    case emailOtp
}

enum AuthSessionHealth: Equatable, Sendable {
    case initializing
    case healthy
    case degraded
    case reauthenticationRequired
}

func didRecoverSession(
    from previous: AuthSessionHealth,
    to current: AuthSessionHealth
) -> Bool {
    previous != .healthy && current == .healthy
}

enum AuthStateSnapshot: String, Equatable, Sendable {
    case signedOut
    case restoring
    case signingIn
    case signedIn
    case loggingOut
}

struct AuthErrorState: Equatable, Sendable {
    let message: String
    let previousState: AuthStateSnapshot
}

enum AuthState: Equatable, Sendable {
    case signedOut
    case restoring(cachedUser: User?, sessionHealth: AuthSessionHealth = .initializing)
    case signingIn(method: AuthSignInMethod?)
    case signedIn(sessionHealth: AuthSessionHealth = .healthy)
    case loggingOut
    case error(AuthErrorState)

    var snapshot: AuthStateSnapshot {
        switch self {
        case .signedOut:
            .signedOut
        case .restoring:
            .restoring
        case .signingIn:
            .signingIn
        case .signedIn:
            .signedIn
        case .loggingOut:
            .loggingOut
        case .error(let errorState):
            errorState.previousState
        }
    }

    var isBusy: Bool {
        switch self {
        case .restoring, .signingIn, .loggingOut:
            true
        case .signedOut, .signedIn, .error:
            false
        }
    }

    var isAuthenticated: Bool {
        if case .signedIn = self {
            return true
        }
        return false
    }

    var errorMessage: String? {
        if case .error(let errorState) = self {
            return errorState.message
        }
        return nil
    }

    var sessionHealth: AuthSessionHealth? {
        switch self {
        case .restoring(_, let sessionHealth), .signedIn(let sessionHealth):
            sessionHealth
        case .signedOut, .signingIn, .loggingOut, .error:
            nil
        }
    }

    var isReauthenticationRequired: Bool {
        sessionHealth == .reauthenticationRequired
    }

    var isSessionDegraded: Bool {
        guard let sessionHealth else {
            return false
        }
        return sessionHealth == .degraded || sessionHealth == .reauthenticationRequired
    }
}

extension AuthState {
    static func failed(
        message: String,
        previousState: AuthStateSnapshot = .signedOut
    ) -> AuthState {
        .error(AuthErrorState(message: message, previousState: previousState))
    }
}
