import Foundation
import Observation

@MainActor
@Observable
final class LoginFlowController {
    private let sessionController: AuthSessionController
    private let tokenStore: SecureTokenStore
    private let googleSignInService: any GoogleIDTokenFetching
    private let googleBackendSignInService: any GoogleBackendSigningIn
    private let emailOtpStartService: any EmailOtpStarting
    private let emailOtpVerifyService: any EmailOtpVerifying
    private let debugSkipLoginEnabled: Bool

    var email = ""
    var otpCode = ""
    private(set) var otpChallenge: OtpChallenge?
    private(set) var errorMessage: String?

    init(
        sessionController: AuthSessionController,
        tokenStore: SecureTokenStore,
        googleSignInService: any GoogleIDTokenFetching,
        googleBackendSignInService: any GoogleBackendSigningIn,
        emailOtpStartService: any EmailOtpStarting,
        emailOtpVerifyService: any EmailOtpVerifying,
        debugSkipLoginEnabled: Bool = _isDebugAssertConfiguration()
    ) {
        self.sessionController = sessionController
        self.tokenStore = tokenStore
        self.googleSignInService = googleSignInService
        self.googleBackendSignInService = googleBackendSignInService
        self.emailOtpStartService = emailOtpStartService
        self.emailOtpVerifyService = emailOtpVerifyService
        self.debugSkipLoginEnabled = debugSkipLoginEnabled
    }

    convenience init(
        sessionController: AuthSessionController,
        debugSkipLoginEnabled: Bool = _isDebugAssertConfiguration()
    ) {
        self.init(
            sessionController: sessionController,
            tokenStore: SecureTokenStore(),
            googleSignInService: GoogleSignInService(),
            googleBackendSignInService: GoogleBackendSignInService(),
            emailOtpStartService: EmailOtpStartService(),
            emailOtpVerifyService: EmailOtpVerifyService(),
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
            let idToken = try await googleSignInService.fetchGoogleIDToken()
            let result = try await googleBackendSignInService.signIn(idToken: idToken)
            try tokenStore.saveTokens(result.tokens)
            try sessionController.completeSignIn(user: result.user)
            otpChallenge = nil
            otpCode = ""
        } catch let error as GoogleLocalSignInError where error == .canceled {
            sessionController.failSignIn(message: "Google sign-in canceled")
            errorMessage = "Google sign-in canceled"
        } catch {
            let message = error.localizedDescription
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
            otpChallenge = try await emailOtpStartService.requestOtp(email: trimmedEmail)
            sessionController.restoreCachedUser()
        } catch {
            let message = error.localizedDescription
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
            let result = try await emailOtpVerifyService.verifyOtp(
                email: trimmedEmail,
                otpCode: otpCode.trimmingCharacters(in: .whitespacesAndNewlines),
                challenge: otpChallenge
            )
            try tokenStore.saveTokens(result.tokens)
            try sessionController.completeSignIn(user: result.user)
            self.otpChallenge = nil
            otpCode = ""
        } catch {
            let message = error.localizedDescription
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    func resetOtpFlow() {
        otpChallenge = nil
        otpCode = ""
        errorMessage = nil
        sessionController.restoreCachedUser()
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
            let message = error.localizedDescription
            sessionController.failSignIn(message: message)
            errorMessage = message
        }
    }

    static func isValidEmail(_ value: String) -> Bool {
        guard !value.isEmpty, value.count <= 254, !value.contains("..") else {
            return false
        }

        let pattern = #"^[A-Za-z0-9+_.%-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$"#
        return value.range(of: pattern, options: .regularExpression) != nil
    }
}
