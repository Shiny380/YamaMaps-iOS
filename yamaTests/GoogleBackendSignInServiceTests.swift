import Foundation
import Testing
@testable import yama

@MainActor
struct GoogleBackendSignInServiceTests {

    @Test func payloadMatchesAndroidContract() throws {
        let payload = GoogleBackendSignInService.googlePayload(idToken: "google-id-token")
        let data = try JSONSerialization.data(withJSONObject: payload)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let oauthTokens = try #require(object["oAuthTokens"] as? [String: String])

        #expect(object["thirdPartyId"] as? String == "google")
        #expect(oauthTokens["id_token"] == "google-id-token")
    }

    @Test func successfulResponseParsesUserAndTokens() async throws {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(
                statusCode: 200,
                headers: [
                    "st-access-token": "access-token",
                    "st-refresh-token": "refresh-token"
                ],
                body: Data("{\"user\":{\"id\":\"user-1\",\"displayName\":\"Taylor\",\"email\":\"taylor@example.com\"}}".utf8)
            )
        )
        let service = GoogleBackendSignInService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com/")),
            requestPerformer: performer
        )

        let result = try await service.signIn(idToken: "google-id-token")

        #expect(result.user == User(id: "user-1", displayName: "Taylor", email: "taylor@example.com"))
        #expect(result.tokens == SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
        #expect(performer.calls.count == 1)
        #expect(performer.calls[0].url.absoluteString == "https://example.com/v0/auth/signinup")
        #expect(performer.calls[0].headers["st-auth-mode"] == "header")
    }

    @Test func blankUserIDFallsBackToEmail() throws {
        let user = try GoogleBackendSignInService.parseUser(
            from: Data("{\"user\":{\"id\":\"\",\"displayName\":\"\",\"email\":\"person@example.com\"}}".utf8)
        )

        #expect(user == User(id: "person@example.com", displayName: nil, email: "person@example.com"))
    }

    @Test func missingAccessTokenThrows() async {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(
                statusCode: 200,
                headers: ["st-refresh-token": "refresh-token"],
                body: Data("{\"user\":{\"id\":\"user-1\"}}".utf8)
            )
        )
        let service = GoogleBackendSignInService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com")),
            requestPerformer: performer
        )

        await #expect(throws: GoogleBackendSignInError.missingAccessToken) {
            try await service.signIn(idToken: "google-id-token")
        }
    }
}

