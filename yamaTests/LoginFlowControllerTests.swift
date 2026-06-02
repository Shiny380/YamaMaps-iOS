import Foundation
import Testing
@testable import yama

@MainActor
struct LoginFlowControllerTests {

    @Test func emailValidationMatchesPortRules() {
        #expect(LoginFlowController.isValidEmail("user@example.com"))
        #expect(LoginFlowController.isValidEmail("bad..email@example.com") == false)
        #expect(LoginFlowController.isValidEmail("missing-at") == false)
        #expect(LoginFlowController.isValidEmail(String(repeating: "a", count: 255) + "@example.com") == false)
    }

    @Test func otpInputKeepsDigitsOnlyAndCapsLength() {
        let controller = makeController()

        controller.updateOtpCode("12ab34cd56789")

        #expect(controller.otpCode == "12345678")
    }

    @Test func googleFlowSignsInAndPersistsTokens() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let controller = LoginFlowController(
            sessionController: sessionController,
            tokenStore: SecureTokenStore(keychain: keychain),
            googleSignInService: StubGoogleIDTokenFetcher(result: .success("google-token")),
            googleBackendSignInService: StubGoogleBackendSigner(
                result: .success(
                    ThirdPartyVerifyResult(
                        user: User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"),
                        tokens: SessionTokens(accessToken: "access", refreshToken: "refresh")
                    )
                )
            ),
            emailOtpStartService: StubEmailOtpStarter(),
            emailOtpVerifyService: StubEmailOtpVerifier(),
            debugSkipLoginEnabled: false
        )

        await controller.signInWithGoogle()

        #expect(sessionController.currentUser == User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"))
        #expect(sessionController.authState == .signedIn)
        #expect(try SecureTokenStore(keychain: keychain).loadTokens() == SessionTokens(accessToken: "access", refreshToken: "refresh"))
        #expect(controller.errorMessage == nil)
    }

    @Test func emailOtpFlowRequestsThenVerifies() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let challenge = OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com")
        let controller = LoginFlowController(
            sessionController: sessionController,
            tokenStore: SecureTokenStore(keychain: keychain),
            googleSignInService: StubGoogleIDTokenFetcher(result: .success("unused")),
            googleBackendSignInService: StubGoogleBackendSigner(result: .failure(StubFailure(message: "unused"))),
            emailOtpStartService: StubEmailOtpStarter(result: .success(challenge)),
            emailOtpVerifyService: StubEmailOtpVerifier(
                result: .success(
                    PasswordlessVerifyResult(
                        user: User(id: "user@example.com", displayName: nil, email: "user@example.com"),
                        tokens: SessionTokens(accessToken: "access-2", refreshToken: "refresh-2")
                    )
                )
            ),
            debugSkipLoginEnabled: false
        )
        controller.email = "user@example.com"

        await controller.requestOtp()
        #expect(controller.awaitingOtp)

        controller.updateOtpCode("123456")
        await controller.verifyOtp()

        #expect(sessionController.currentUser == User(id: "user@example.com", displayName: nil, email: "user@example.com"))
        #expect(sessionController.authState == .signedIn)
        #expect(controller.awaitingOtp == false)
        #expect(try SecureTokenStore(keychain: keychain).loadTokens() == SessionTokens(accessToken: "access-2", refreshToken: "refresh-2"))
    }

    @Test func resetOtpFlowClearsTransientState() async {
        let controller = makeController()
        controller.email = "user@example.com"
        await controller.requestOtp()
        controller.updateOtpCode("123456")

        controller.resetOtpFlow()

        #expect(controller.awaitingOtp == false)
        #expect(controller.otpCode.isEmpty)
        #expect(controller.errorMessage == nil)
    }

    @Test func debugSkipLoginCreatesFakeLocalUser() {
        let controller = makeController(debugSkipLoginEnabled: true)
        controller.email = ""

        controller.skipLoginTemporarily()

        #expect(controller.showTemporarySkipLogin)
    }
}

@MainActor
func makeController(debugSkipLoginEnabled: Bool = false) -> LoginFlowController {
    let storage = SharedInMemoryKeyValueStore()
    let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
    return LoginFlowController(
        sessionController: sessionController,
        tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
        googleSignInService: StubGoogleIDTokenFetcher(result: .success("google-token")),
        googleBackendSignInService: StubGoogleBackendSigner(result: .failure(StubFailure(message: "unused"))),
        emailOtpStartService: StubEmailOtpStarter(
            result: .success(OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com"))
        ),
        emailOtpVerifyService: StubEmailOtpVerifier(),
        debugSkipLoginEnabled: debugSkipLoginEnabled
    )
}

struct StubGoogleIDTokenFetcher: GoogleIDTokenFetching {
    let result: Result<String, Error>

    func fetchGoogleIDToken() async throws -> String {
        try result.get()
    }
}

struct StubGoogleBackendSigner: GoogleBackendSigningIn {
    let result: Result<ThirdPartyVerifyResult, Error>

    func signIn(idToken: String) async throws -> ThirdPartyVerifyResult {
        try result.get()
    }
}

struct StubEmailOtpStarter: EmailOtpStarting {
    let result: Result<OtpChallenge, Error>

    init(result: Result<OtpChallenge, Error> = .success(OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com"))) {
        self.result = result
    }

    func requestOtp(email: String) async throws -> OtpChallenge {
        try result.get()
    }
}

struct StubEmailOtpVerifier: EmailOtpVerifying {
    let result: Result<PasswordlessVerifyResult, Error>

    init(result: Result<PasswordlessVerifyResult, Error> = .failure(StubFailure(message: "unused"))) {
        self.result = result
    }

    func verifyOtp(email: String, otpCode: String, challenge: OtpChallenge) async throws -> PasswordlessVerifyResult {
        try result.get()
    }
}
