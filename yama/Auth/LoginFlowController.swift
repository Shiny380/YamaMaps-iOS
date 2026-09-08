import Foundation
import Observation

@MainActor
@Observable
final class LoginFlowController {
    private let sessionController: AuthSessionController
    private let authRepository: any SupabaseAuthing
    private let googleSignInService: any GoogleIDTokenFetching
    private let appleSignInService: any AppleIDTokenFetching
    private let debugSkipLoginEnabled: Bool

    var email = ""
    var otpCode = ""
    private(set) var otpChallenge: OtpChallenge?
    private(set) var errorMessage: String?

    init(
        sessionController: AuthSessionController,
        authRepository: any SupabaseAuthing,
        googleSignInService: any GoogleIDTokenFetching,
        appleSignInService: (any AppleIDTokenFetching)? = nil,
        debugSkipLoginEnabled: Bool = _isDebugAssertConfiguration()
    ) {
        self.sessionController = sessionController
        self.authRepository = authRepository
        self.googleSignInService = googleSignInService
        self.appleSignInService = appleSignInService ?? AppleSignInService()
        self.debugSkipLoginEnabled = debugSkipLoginEnabled
    }

    convenience init(
        sessionController: AuthSessionController,
        debugSkipLoginEnabled: Bool = _isDebugAssertConfiguration()
    ) {
        self.init(
            sessionController: sessionController,
            authRepository: SupabaseAuthRepository(
                unauthorizedNotifier: sessionController.unauthorizedNotifier
            ),
            googleSignInService: GoogleSignInService(),
            debugSkipLoginEnabled: debugSkipLoginEnabled
        )
    }

    var isLoading: Bool {
        sessionController.authState.isBusy
    }

    var isEmailValid: Bool {
        Self.isValidEmail(trimmedEmail)
    }

    var awaitingOtp: Bool {
        otpChallenge != nil
    }

    var showTemporarySkipLogin: Bool {
        debugSkipLoginEnabled
    }

    var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func updateEmail(_ value: String) {
        email = value
    }

    func updateOtpCode(_ value: String) {
        otpCode = String(value.filter(\.isNumber).prefix(8))
    }

    func signInWithGoogle() async {
        sessionController.beginSignIn(method: .google)
        errorMessage = nil

        do {
            let googleIDToken = try await googleSignInService.fetchGoogleIDToken()
            let user = try await authRepository.signInWithGoogle(
                idToken: googleIDToken.idToken,
                nonce: googleIDToken.nonce
            )
            try sessionController.completeSignIn(user: user)
            otpChallenge = nil
            otpCode = ""
        } catch {
            let message = userFacingGoogleErrorMessage(for: error)
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    func signInWithApple() async {
        sessionController.beginSignIn(method: .apple)
        errorMessage = nil

        do {
            let appleIDToken = try await appleSignInService.fetchAppleIDToken()
            let user = try await authRepository.signInWithApple(
                idToken: appleIDToken.idToken,
                nonce: appleIDToken.nonce,
                fullName: appleIDToken.fullName
            )
            try sessionController.completeSignIn(user: user)
            otpChallenge = nil
            otpCode = ""
        } catch {
            let message = userFacingAppleErrorMessage(for: error)
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    func requestOtp() async {
        guard isEmailValid else {
            sessionController.failSignIn(message: "Enter a valid email address")
            errorMessage = "Enter a valid email address"
            return
        }

        sessionController.beginSignIn(method: .emailOtp)
        errorMessage = nil

        do {
            try await authRepository.requestEmailOtp(email: trimmedEmail)
            otpChallenge = OtpChallenge(email: trimmedEmail)
            sessionController.awaitOtpVerification()
        } catch {
            let message = "Could not send one-time code. Try again."
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    func verifyOtp() async {
        guard let otpChallenge else {
            sessionController.failSignIn(message: "Request a one-time code first")
            errorMessage = "Request a one-time code first"
            return
        }

        sessionController.beginSignIn(method: .emailOtp)
        errorMessage = nil

        do {
            let user = try await authRepository.verifyEmailOtp(
                email: otpChallenge.email,
                otpCode: otpCode.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            try sessionController.completeSignIn(user: user)
            self.otpChallenge = nil
            otpCode = ""
        } catch {
            let message = "Could not verify one-time code. Check code and try again."
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    func resetOtpFlow() {
        otpChallenge = nil
        otpCode = ""
        errorMessage = nil
        sessionController.restoreCachedUserState()
    }

    func clearCredentials() {
        email = ""
        otpChallenge = nil
        otpCode = ""
        errorMessage = nil
    }

    func skipLoginTemporarily() {
        let fallbackEmail = trimmedEmail.isEmpty ? "temporary.user@local.test" : trimmedEmail
        let fakeUser = User(
            id: "temporary-skip-user",
            displayName: "Temporary User",
            email: fallbackEmail
        )

        do {
            try sessionController.completeSignIn(user: fakeUser)
            errorMessage = nil
            otpChallenge = nil
            otpCode = ""
        } catch {
            let message = "Could not sign in right now. Try again."
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    private func userFacingAppleErrorMessage(for error: Error) -> String {
        if let appleError = error as? AppleLocalSignInError,
           appleError == .canceled {
            return "Apple sign-in canceled"
        }

        return "Could not sign in with Apple. Try again."
    }

    private func userFacingGoogleErrorMessage(for error: Error) -> String {
        if let googleError = error as? GoogleLocalSignInError,
           googleError == .canceled {
            return "Google sign-in canceled"
        }

        return "Could not sign in with Google. Try again."
    }

    static func isValidEmail(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 254, !value.contains("..") else {
            return false
        }

        let pattern = #"^[A-Za-z0-9+_.%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }
}
