import Foundation

protocol EmailOtpVerifying {
    func verifyOtp(email: String, otpCode: String, challenge: OtpChallenge) async throws -> PasswordlessVerifyResult
}

struct PasswordlessVerifyResult: Equatable, Sendable {
    let user: User
    let tokens: SessionTokens
}

enum EmailOtpVerifyError: Error, Equatable {
    case invalidResponse(statusCode: Int)
    case invalidResponseBody
    case missingAccessToken
}

struct EmailOtpVerifyService: EmailOtpVerifying {
    private let configuration: AuthServerConfiguration
    private let requestPerformer: any AuthRequestPerforming

    init(
        configuration: AuthServerConfiguration = AuthServerConfiguration(),
        requestPerformer: any AuthRequestPerforming = URLSessionAuthRequestPerformer()
    ) {
        self.configuration = configuration
        self.requestPerformer = requestPerformer
    }

    func verifyOtp(email: String, otpCode: String, challenge: OtpChallenge) async throws -> PasswordlessVerifyResult {
        let url = try configuration.authPasswordlessVerifyURL()
        let body = try JSONSerialization.data(
            withJSONObject: Self.payload(email: email, otpCode: otpCode, challenge: challenge)
        )
        let response = try await requestPerformer.post(
            url: url,
            headers: ["st-auth-mode": "header"],
            body: body
        )

        guard (200..<300).contains(response.statusCode) else {
            throw EmailOtpVerifyError.invalidResponse(statusCode: response.statusCode)
        }

        guard let accessToken = Self.header(named: "st-access-token", in: response.headers),
              !accessToken.isEmpty else {
            throw EmailOtpVerifyError.missingAccessToken
        }

        let user = try Self.parseUser(from: response.body, fallbackEmail: email)
        let refreshToken = Self.header(named: "st-refresh-token", in: response.headers)

        return PasswordlessVerifyResult(
            user: user,
            tokens: SessionTokens(accessToken: accessToken, refreshToken: refreshToken)
        )
    }

    static func payload(email: String, otpCode: String, challenge: OtpChallenge) -> [String: Any] {
        [
            "email": email,
            "otp": otpCode,
            "code": otpCode,
            "deviceId": challenge.deviceID,
            "preAuthSessionId": challenge.preAuthSessionID,
            "userInputCode": otpCode
        ]
    }

    static func parseUser(from body: Data, fallbackEmail: String? = nil) throws -> User {
        guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            throw EmailOtpVerifyError.invalidResponseBody
        }
        let userJSON = object["user"] as? [String: Any]
        let email = stringValue(userJSON?["email"]) ?? fallbackEmail
        let id = stringValue(userJSON?["id"]) ?? email ?? ""
        let displayName = stringValue(userJSON?["displayName"])

        return User(id: id, displayName: displayName, email: email)
    }

    private static func header(named name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    private static func stringValue(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else {
            return nil
        }
        return string
    }
}
