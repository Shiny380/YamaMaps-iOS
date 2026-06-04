import Foundation
import Testing
@testable import yama

@MainActor
struct EmailOtpStartServiceTests {

    @Test func payloadMatchesAndroidContract() throws {
        let payload = EmailOtpStartService.payload(email: "user@example.com")
        let data = try JSONSerialization.data(withJSONObject: payload)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])

        #expect(object == ["email": "user@example.com"])
    }

    @Test func parsesPrimaryChallengeKeys() throws {
        let challenge = try EmailOtpStartService.parseChallenge(
            from: Data("{\"deviceId\":\"device-1\",\"preAuthSessionId\":\"preauth-1\"}".utf8),
            email: "user@example.com"
        )

        #expect(challenge == OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com"))
    }

    @Test func fallsBackAcrossChallengeKeys() throws {
        let challenge = try EmailOtpStartService.parseChallenge(
            from: Data("{\"challengeId\":\"challenge-1\",\"flowId\":\"flow-1\"}".utf8),
            email: "user@example.com"
        )

        #expect(challenge == OtpChallenge(deviceID: "challenge-1", preAuthSessionID: "flow-1", email: "user@example.com"))
    }

    @Test func missingChallengeIdentifiersThrows() async {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(statusCode: 200, headers: [:], body: Data("{}".utf8))
        )
        let service = EmailOtpStartService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com")),
            requestPerformer: performer
        )

        await #expect(throws: EmailOtpStartError.missingChallengeIdentifier) {
            try await service.requestOtp(email: "user@example.com")
        }
    }

    @Test func requestUsesPasswordlessStartEndpointAndHeader() async throws {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(
                statusCode: 200,
                headers: [:],
                body: Data("{\"deviceId\":\"device-1\",\"preAuthSessionId\":\"preauth-1\"}".utf8)
            )
        )
        let service = EmailOtpStartService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com/")),
            requestPerformer: performer
        )

        _ = try await service.requestOtp(email: "user@example.com")

        #expect(performer.calls.count == 1)
        #expect(performer.calls[0].url.absoluteString == "https://example.com/v0/auth/signinup/code")
        #expect(performer.calls[0].headers["st-auth-mode"] == "header")
    }
}
