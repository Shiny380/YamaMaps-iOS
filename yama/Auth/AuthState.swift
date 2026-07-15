import Foundation

enum AuthSignInMethod: String, Equatable, Sendable {
    case google
    case emailOtp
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
    case restoring
    case signingIn(method: AuthSignInMethod?)
    case signedIn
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
}

extension AuthState {
    static func failed(
        message: String,
        previousState: AuthStateSnapshot = .signedOut
    ) -> AuthState {
        .error(AuthErrorState(message: message, previousState: previousState))
    }
}
