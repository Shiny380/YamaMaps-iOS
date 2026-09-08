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

    @Test func googleFlowSignsInWithNonceAndPersistsUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let authRepository = StubSupabaseAuthRepository(
            googleSignInResult: .success(User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"))
        )
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: authRepository,
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "google-token", nonce: "nonce-123"))
            ),
            debugSkipLoginEnabled: false
        )

        await controller.signInWithGoogle()

        #expect(sessionController.currentUser == User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"))
        #expect(sessionController.authState == .signedIn(sessionHealth: .healthy))
        #expect(authRepository.googleSignInCalls == [GoogleSignInCall(idToken: "google-token", nonce: "nonce-123")])
        #expect(controller.errorMessage == nil)

        var reloadedStore = CachedUserStore(storage: storage)
        #expect(try reloadedStore.loadUser() == User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"))
    }

    @Test func appleFlowSignsInWithNonceNameAndPersistsUser() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let authRepository = StubSupabaseAuthRepository(
            appleSignInResult: .success(User(id: "user-1", displayName: "Taylor Lane", email: "taylor@example.com"))
        )
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: authRepository,
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "unused", nonce: "unused"))
            ),
            appleSignInService: StubAppleIDTokenFetcher(
                result: .success(AppleIDTokenResult(
                    idToken: "apple-token",
                    nonce: "nonce-123",
                    fullName: AppleFullName(givenName: "Taylor", familyName: "Lane")
                ))
            ),
            debugSkipLoginEnabled: false
        )

        await controller.signInWithApple()

        #expect(sessionController.currentUser == User(id: "user-1", displayName: "Taylor Lane", email: "taylor@example.com"))
        #expect(sessionController.authState == .signedIn(sessionHealth: .healthy))
        #expect(authRepository.appleSignInCalls == [AppleSignInCall(
            idToken: "apple-token",
            nonce: "nonce-123",
            fullName: AppleFullName(givenName: "Taylor", familyName: "Lane")
        )])
        #expect(controller.errorMessage == nil)
    }

    @Test func appleFlowShowsCancellationMessage() async {
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()))
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: StubSupabaseAuthRepository(),
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "unused", nonce: "unused"))
            ),
            appleSignInService: StubAppleIDTokenFetcher(result: .failure(AppleLocalSignInError.canceled)),
            debugSkipLoginEnabled: false
        )

        await controller.signInWithApple()

        #expect(controller.errorMessage == "Apple sign-in canceled")
        #expect(sessionController.authState.errorMessage == "Apple sign-in canceled")
    }

    @Test func emailOtpFlowRequestsThenVerifiesViaRepository() async throws {
        let storage = SharedInMemoryKeyValueStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let authRepository = StubSupabaseAuthRepository(
            verifyEmailOtpResult: .success(User(id: "user@example.com", displayName: nil, email: "user@example.com"))
        )
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: authRepository,
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "unused", nonce: "unused"))
            ),
            debugSkipLoginEnabled: false
        )
        controller.email = "user@example.com"

        await controller.requestOtp()
        #expect(controller.awaitingOtp)
        #expect(controller.otpChallenge == OtpChallenge(email: "user@example.com"))
        #expect(sessionController.currentUser == nil)
        #expect(sessionController.authState == .signedOut)
        #expect(controller.isLoading == false)
        #expect(authRepository.requestEmailOtpCalls == ["user@example.com"])

        controller.updateOtpCode("123456")
        await controller.verifyOtp()

        #expect(sessionController.currentUser == User(id: "user@example.com", displayName: nil, email: "user@example.com"))
        #expect(sessionController.authState == .signedIn(sessionHealth: .healthy))
        #expect(controller.awaitingOtp == false)
        #expect(authRepository.verifyEmailOtpCalls == [VerifyEmailOtpCall(email: "user@example.com", otpCode: "123456")])

        var reloadedStore = CachedUserStore(storage: storage)
        #expect(try reloadedStore.loadUser() == User(id: "user@example.com", displayName: nil, email: "user@example.com"))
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

    @Test func clearCredentialsRemovesEmailAndOtpState() async {
        let controller = makeController()
        controller.email = "user@example.com"
        await controller.requestOtp()
        controller.updateOtpCode("123456")

        controller.clearCredentials()

        #expect(controller.email.isEmpty)
        #expect(controller.otpCode.isEmpty)
        #expect(controller.awaitingOtp == false)
        #expect(controller.errorMessage == nil)
    }

    @Test func googleFlowSanitizesFailureMessage() async {
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()))
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: StubSupabaseAuthRepository(),
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .failure(StubFailure(message: "Missing presentation context"))
            ),
            debugSkipLoginEnabled: false
        )

        await controller.signInWithGoogle()

        #expect(controller.errorMessage == "Could not sign in with Google. Try again.")
        #expect(sessionController.authState.errorMessage == "Could not sign in with Google. Try again.")
    }

    @Test func emailOtpRequestSanitizesFailureMessage() async {
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()))
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: StubSupabaseAuthRepository(
                requestEmailOtpResult: .failure(StubFailure(message: "Email code verified but no session was returned"))
            ),
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "unused", nonce: "unused"))
            ),
            debugSkipLoginEnabled: false
        )
        controller.email = "user@example.com"

        await controller.requestOtp()

        #expect(controller.errorMessage == "Could not send one-time code. Try again.")
        #expect(sessionController.authState.errorMessage == "Could not send one-time code. Try again.")
    }

    @Test func emailOtpVerifySanitizesFailureMessage() async {
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: SharedInMemoryKeyValueStore()))
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: StubSupabaseAuthRepository(
                verifyEmailOtpResult: .failure(StubFailure(message: "Missing authenticated user"))
            ),
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "unused", nonce: "unused"))
            ),
            debugSkipLoginEnabled: false
        )
        controller.email = "user@example.com"
        await controller.requestOtp()
        controller.updateOtpCode("123456")

        await controller.verifyOtp()

        #expect(controller.errorMessage == "Could not verify one-time code. Check code and try again.")
        #expect(sessionController.authState.errorMessage == "Could not verify one-time code. Check code and try again.")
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
        authRepository: StubSupabaseAuthRepository(),
        googleSignInService: StubGoogleIDTokenFetcher(
            result: .success(GoogleIDTokenResult(idToken: "google-token", nonce: "nonce-1"))
        ),
        debugSkipLoginEnabled: debugSkipLoginEnabled
    )
}

@MainActor
struct StubAppleIDTokenFetcher: AppleIDTokenFetching {
    let result: Result<AppleIDTokenResult, Error>

    func fetchAppleIDToken() async throws -> AppleIDTokenResult {
        try result.get()
    }
}

struct StubGoogleIDTokenFetcher: GoogleIDTokenFetching {
    let result: Result<GoogleIDTokenResult, Error>

    func fetchGoogleIDToken() async throws -> GoogleIDTokenResult {
        try result.get()
    }
}

struct AppleSignInCall: Equatable {
    let idToken: String
    let nonce: String
    let fullName: AppleFullName?
}

struct VerifyEmailOtpCall: Equatable {
    let email: String
    let otpCode: String
}

struct GoogleSignInCall: Equatable {
    let idToken: String
    let nonce: String
}

final class StubSupabaseAuthRepository: SupabaseAuthing {
    let requestEmailOtpResult: Result<Void, Error>
    let verifyEmailOtpResult: Result<User, Error>
    let googleSignInResult: Result<User, Error>
    let appleSignInResult: Result<User, Error>
    private let authStateStream = AsyncStream<ObservedSessionState> { continuation in
        continuation.yield(.initializing)
    }

    private(set) var requestEmailOtpCalls: [String] = []
    private(set) var verifyEmailOtpCalls: [VerifyEmailOtpCall] = []
    private(set) var googleSignInCalls: [GoogleSignInCall] = []
    private(set) var appleSignInCalls: [AppleSignInCall] = []

    init(
        requestEmailOtpResult: Result<Void, Error> = .success(()),
        verifyEmailOtpResult: Result<User, Error> = .failure(StubFailure(message: "unused")),
        googleSignInResult: Result<User, Error> = .failure(StubFailure(message: "unused")),
        appleSignInResult: Result<User, Error> = .failure(StubFailure(message: "unused"))
    ) {
        self.requestEmailOtpResult = requestEmailOtpResult
        self.verifyEmailOtpResult = verifyEmailOtpResult
        self.googleSignInResult = googleSignInResult
        self.appleSignInResult = appleSignInResult
    }

    func cachedUser() throws -> User? {
        nil
    }

    func restoreSession() async -> SessionRestoreResult {
        .noSession
    }

    func requestEmailOtp(email: String) async throws {
        requestEmailOtpCalls.append(email)
        try requestEmailOtpResult.get()
    }

    func verifyEmailOtp(email: String, otpCode: String) async throws -> User {
        verifyEmailOtpCalls.append(VerifyEmailOtpCall(email: email, otpCode: otpCode))
        return try verifyEmailOtpResult.get()
    }

    func signInWithGoogle(idToken: String, nonce: String) async throws -> User {
        googleSignInCalls.append(GoogleSignInCall(idToken: idToken, nonce: nonce))
        return try googleSignInResult.get()
    }

    func signInWithApple(idToken: String, nonce: String, fullName: AppleFullName?) async throws -> User {
        appleSignInCalls.append(AppleSignInCall(idToken: idToken, nonce: nonce, fullName: fullName))
        return try appleSignInResult.get()
    }

    func signOut() async {}

    func refreshCurrentSession() async -> SupabaseSessionRefreshResult {
        .transientFailure
    }

    func clearLocalSession(notifyUnauthorized: Bool) async {}

    func currentAccessToken() async -> String? {
        nil
    }

    func authStateChanges() async -> AsyncStream<ObservedSessionState> {
        authStateStream
    }

    func emitAuthSignal(_ signal: AuthSignal) async {}
}
