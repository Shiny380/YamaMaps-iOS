import Foundation
import Testing
@testable import yama

@MainActor
struct AuthParityTests {

    @Test func debugSkipLoginCreatesFakeUserWithoutRealTokens() throws {
        let storage = SharedInMemoryKeyValueStore()
        let keychain = SharedInMemoryKeychainStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let controller = LoginFlowController(
            sessionController: sessionController,
            tokenStore: SecureTokenStore(keychain: keychain),
            googleSignInService: StubGoogleIDTokenFetcher(result: .success("unused")),
            googleBackendSignInService: StubGoogleBackendSigner(result: .failure(StubFailure(message: "unused"))),
            emailOtpStartService: StubEmailOtpStarter(),
            emailOtpVerifyService: StubEmailOtpVerifier(),
            debugSkipLoginEnabled: true
        )

        controller.skipLoginTemporarily()

        #expect(sessionController.currentUser == User(
            id: "temporary-skip-user",
            displayName: "Temporary User",
            email: "temporary.user@local.test"
        ))
        #expect(sessionController.authState == .signedIn)
        #expect(try SecureTokenStore(keychain: keychain).loadTokens() == nil)
    }

    @Test func invalidEmailBlocksOtpStartWithParityMessage() async {
        let controller = makeController(debugSkipLoginEnabled: false)
        controller.email = "bad..email"

        await controller.requestOtp()

        #expect(controller.awaitingOtp == false)
        #expect(controller.errorMessage == "Enter a valid email address")
        #expect(controller.isLoading == false)
    }

    @Test func authServerConfigurationNormalizesAndRejectsInvalidBaseURLs() throws {
        let config = AuthServerConfiguration(
            configProvider: StubAuthConfigProvider(serverURL: " https://example.com/ ")
        )

        #expect(try config.authSignInUpURL().absoluteString == "https://example.com/v0/auth/signinup")
        #expect(throws: AuthServerConfigurationError.invalidServerURL) {
            _ = try AuthServerConfiguration(
                configProvider: StubAuthConfigProvider(serverURL: "https://example.com/path?bad=1")
            ).authSignInUpURL()
        }
        #expect(throws: AuthServerConfigurationError.invalidServerURL) {
            _ = try AuthServerConfiguration(
                configProvider: StubAuthConfigProvider(serverURL: "https://example.com#bad")
            ).authSignInUpURL()
        }
    }
}
