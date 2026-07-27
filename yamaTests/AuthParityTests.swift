import Foundation
import Supabase
import Testing
@testable import yama

@MainActor
struct AuthParityTests {

    @Test func debugSkipLoginCreatesFakeUserWithoutStartingOtpFlow() {
        let storage = SharedInMemoryKeyValueStore()
        let sessionController = AuthSessionController(cachedUserStore: CachedUserStore(storage: storage))
        let controller = LoginFlowController(
            sessionController: sessionController,
            authRepository: StubSupabaseAuthRepository(),
            googleSignInService: StubGoogleIDTokenFetcher(
                result: .success(GoogleIDTokenResult(idToken: "unused", nonce: "unused"))
            ),
            debugSkipLoginEnabled: true
        )

        controller.skipLoginTemporarily()

        #expect(sessionController.currentUser == User(
            id: "temporary-skip-user",
            displayName: "Temporary User",
            email: "temporary.user@local.test"
        ))
        #expect(sessionController.authState == .signedIn(sessionHealth: .healthy))
        #expect(controller.awaitingOtp == false)
        #expect(controller.errorMessage == nil)
    }

    @Test func invalidEmailBlocksOtpStartWithParityMessage() async {
        let controller = makeController(debugSkipLoginEnabled: false)
        controller.email = "bad..email"

        await controller.requestOtp()

        #expect(controller.awaitingOtp == false)
        #expect(controller.errorMessage == "Enter a valid email address")
        #expect(controller.isLoading == false)
    }

    @Test func supabaseUserMappingMatchesAndroidDisplayNamePriority() {
        let user = makeParitySupabaseUser(
            email: "android-parity@example.com",
            metadata: [
                "displayName": .string("Fourth"),
                "display_name": .string("Third"),
                "name": .string("Second"),
                "full_name": .string("First")
            ]
        )

        #expect(mapSupabaseUser(user) == User(
            id: user.id.uuidString.lowercased(),
            displayName: "First",
            email: "android-parity@example.com"
        ))
    }
}

private func makeParitySupabaseUser(
    email: String?,
    metadata: [String: AnyJSON] = [:]
) -> Supabase.User {
    Supabase.User(
        id: UUID(),
        appMetadata: [:],
        userMetadata: metadata,
        aud: "authenticated",
        email: email,
        createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0)
    )
}
