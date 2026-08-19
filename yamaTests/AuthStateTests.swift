import Testing
@testable import yama

@MainActor
struct AuthStateTests {

    @Test func snapshotsMatchStableStates() {
        #expect(AuthState.signedOut.snapshot == .signedOut)
        #expect(AuthState.restoring(cachedUser: nil).snapshot == .restoring)
        #expect(AuthState.signingIn(method: .google).snapshot == .signingIn)
        #expect(AuthState.signedIn().snapshot == .signedIn)
        #expect(AuthState.loggingOut.snapshot == .loggingOut)
    }

    @Test func errorKeepsPreviousStateSnapshot() {
        let state = AuthState.failed(
            message: "Google sign-in canceled",
            previousState: .signingIn
        )

        #expect(state.snapshot == .signingIn)
        #expect(state.errorMessage == "Google sign-in canceled")
    }

    @Test func busyFlagOnlyCoversInFlightStates() {
        #expect(AuthState.signedOut.isBusy == false)
        #expect(AuthState.restoring(cachedUser: nil).isBusy)
        #expect(AuthState.signingIn(method: .emailOtp).isBusy)
        #expect(AuthState.signedIn().isBusy == false)
        #expect(AuthState.loggingOut.isBusy)
        #expect(AuthState.failed(message: "No session").isBusy == false)
    }

    @Test func authenticatedFlagOnlyCoversSignedInState() {
        #expect(AuthState.signedOut.isAuthenticated == false)
        #expect(AuthState.signingIn(method: nil).isAuthenticated == false)
        #expect(AuthState.signedIn().isAuthenticated)
        #expect(AuthState.loggingOut.isAuthenticated == false)
        #expect(AuthState.failed(message: "Session expired", previousState: .signedIn).isAuthenticated == false)
    }

    @Test func sessionHealthFlagsMatchState() {
        #expect(AuthState.restoring(cachedUser: nil).sessionHealth == .initializing)
        #expect(AuthState.signedIn(sessionHealth: .healthy).isSessionDegraded == false)
        #expect(AuthState.signedIn(sessionHealth: .degraded).isSessionDegraded)
        #expect(AuthState.signedIn(sessionHealth: .reauthenticationRequired).isReauthenticationRequired)
    }

    @Test func detectsSessionRecovery() {
        #expect(didRecoverSession(from: .initializing, to: .healthy))
        #expect(didRecoverSession(from: .reauthenticationRequired, to: .healthy))
        #expect(didRecoverSession(from: .healthy, to: .healthy) == false)
        #expect(didRecoverSession(from: .initializing, to: .degraded) == false)
    }
}
