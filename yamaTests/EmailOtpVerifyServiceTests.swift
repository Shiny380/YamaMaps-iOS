import Foundation
import Testing
@testable import yama

@MainActor
struct EmailOtpVerifyServiceTests {

    @Test func payloadMatchesAndroidContract() throws {
        let challenge = OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com")
        let payload = EmailOtpVerifyService.payload(email: "user@example.com", otpCode: "123456", challenge: challenge)
        let data = try JSONSerialization.data(withJSONObject: payload)
        let object = try #require(JSONSerialization.jsonObject(with: data) as? [String: String])

        #expect(object["email"] == "user@example.com")
        #expect(object["otp"] == "123456")
        #expect(object["code"] == "123456")
        #expect(object["userInputCode"] == "123456")
        #expect(object["deviceId"] == "device-1")
        #expect(object["preAuthSessionId"] == "preauth-1")
    }

    @Test func requestUsesVerifyEndpointAndHeader() async throws {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(
                statusCode: 200,
                headers: ["st-access-token": "access-token"],
                body: Data("{\"user\":{\"id\":\"user-1\",\"email\":\"user@example.com\"}}".utf8)
            )
        )
        let service = EmailOtpVerifyService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com/")),
            requestPerformer: performer
        )

        _ = try await service.verifyOtp(
            email: "user@example.com",
            otpCode: "123456",
            challenge: OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com")
        )

        #expect(performer.calls.count == 1)
        #expect(performer.calls[0].url.absoluteString == "https://example.com/v0/auth/signinup/code/consume")
        #expect(performer.calls[0].headers["st-auth-mode"] == "header")
    }

    @Test func successfulResponseParsesUserAndTokens() async throws {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(
                statusCode: 200,
                headers: [
                    "st-access-token": "access-token",
                    "st-refresh-token": "refresh-token"
                ],
                body: Data("{\"user\":{\"id\":\"\",\"displayName\":\"\",\"email\":\"user@example.com\"}}".utf8)
            )
        )
        let service = EmailOtpVerifyService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com")),
            requestPerformer: performer
        )

        let result = try await service.verifyOtp(
            email: "user@example.com",
            otpCode: "123456",
            challenge: OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com")
        )

        #expect(result.user == User(id: "user@example.com", displayName: nil, email: "user@example.com"))
        #expect(result.tokens == SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
    }

    @Test func missingAccessTokenThrows() async {
        let performer = StubAuthRequestPerformer(
            response: AuthHTTPResponse(
                statusCode: 200,
                headers: [:],
                body: Data("{\"user\":{\"id\":\"user-1\"}}".utf8)
            )
        )
        let service = EmailOtpVerifyService(
            configuration: AuthServerConfiguration(configProvider: StubAuthConfigProvider(serverURL: "https://example.com")),
            requestPerformer: performer
        )

        await #expect(throws: EmailOtpVerifyError.missingAccessToken) {
            try await service.verifyOtp(
                email: "user@example.com",
                otpCode: "123456",
                challenge: OtpChallenge(deviceID: "device-1", preAuthSessionID: "preauth-1", email: "user@example.com")
            )
        }
    }
}
