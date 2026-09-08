import Testing
@testable import yama

@MainActor
struct AppleSignInServiceTests {

    @Test func returnsRawNonceAndPassesHashedNonceToApple() async throws {
        let performer = StubAppleLocalSignInPerformer(
            result: .success(AppleLocalCredential(
                idToken: "apple-token",
                fullName: AppleFullName(givenName: "Taylor", familyName: "Lane")
            ))
        )
        let service = AppleSignInService(
            nonceGenerator: FixedAppleNonceGenerator(nonce: "nonce-123"),
            performer: performer
        )

        let result = try await service.fetchAppleIDToken()

        #expect(result.idToken == "apple-token")
        #expect(result.nonce == "nonce-123")
        #expect(result.fullName == AppleFullName(givenName: "Taylor", familyName: "Lane"))
        #expect(performer.hashedNonces == [hashAppleSignInNonce("nonce-123")])
        #expect(performer.hashedNonces != ["nonce-123"])
    }

    @Test func combinesAppleMiddleNameIntoFullName() {
        let name = AppleFullName(givenName: "Taylor", middleName: "Morgan", familyName: "Lane")

        #expect(name.fullName == "Taylor Morgan Lane")
    }

    @Test func rejectsBlankAppleIDToken() async {
        let service = AppleSignInService(
            nonceGenerator: FixedAppleNonceGenerator(nonce: "nonce"),
            performer: StubAppleLocalSignInPerformer(
                result: .success(AppleLocalCredential(idToken: " ", fullName: nil))
            )
        )

        await #expect(throws: AppleLocalSignInError.missingIDToken) {
            try await service.fetchAppleIDToken()
        }
    }

    @Test func preservesAppleCancellation() async {
        let service = AppleSignInService(
            nonceGenerator: FixedAppleNonceGenerator(nonce: "nonce"),
            performer: StubAppleLocalSignInPerformer(result: .failure(AppleLocalSignInError.canceled))
        )

        await #expect(throws: AppleLocalSignInError.canceled) {
            try await service.fetchAppleIDToken()
        }
    }
}

private struct FixedAppleNonceGenerator: AppleNonceGenerating {
    let nonce: String

    func makeNonce() -> String {
        nonce
    }
}

@MainActor
private final class StubAppleLocalSignInPerformer: AppleLocalSignInPerforming {
    let result: Result<AppleLocalCredential, Error>
    private(set) var hashedNonces: [String] = []

    init(result: Result<AppleLocalCredential, Error>) {
        self.result = result
    }

    func signIn(hashedNonce: String) async throws -> AppleLocalCredential {
        hashedNonces.append(hashedNonce)
        return try result.get()
    }
}
