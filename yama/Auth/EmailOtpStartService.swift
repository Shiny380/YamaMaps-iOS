import Foundation

enum EmailOtpStartError: Error, Equatable {
    case invalidResponse(statusCode: Int)
    case invalidResponseBody
    case missingChallengeIdentifier
}

protocol EmailOtpStarting {
    func requestOtp(email: String) async throws -> OtpChallenge
}

struct EmailOtpStartService: EmailOtpStarting {
    private let configuration: AuthServerConfiguration
    private let requestPerformer: any AuthRequestPerforming

    init(
        configuration: AuthServerConfiguration = AuthServerConfiguration(),
        requestPerformer: any AuthRequestPerforming = URLSessionAuthRequestPerformer()
    ) {
        self.configuration = configuration
        self.requestPerformer = requestPerformer
    }

    func requestOtp(email: String) async throws -> OtpChallenge {
        let url = try configuration.authPasswordlessStartURL()
        let body = try JSONSerialization.data(withJSONObject: Self.payload(email: email))
        let response = try await requestPerformer.post(
            url: url,
            headers: ["st-auth-mode": "header"],
            body: body
        )

        guard (200..<300).contains(response.statusCode) else {
            throw EmailOtpStartError.invalidResponse(statusCode: response.statusCode)
        }

        return try Self.parseChallenge(from: response.body, email: email)
    }

    static func payload(email: String) -> [String: Any] {
        ["email": email]
    }

    static func parseChallenge(from body: Data, email: String) throws -> OtpChallenge {
        guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            throw EmailOtpStartError.invalidResponseBody
        }

        let deviceID = stringValue(object["deviceId"])
            ?? stringValue(object["challengeId"])
            ?? stringValue(object["flowId"])
        let preAuthSessionID = stringValue(object["preAuthSessionId"])
            ?? stringValue(object["flowId"])
            ?? stringValue(object["challengeId"])

        guard let deviceID, let preAuthSessionID else {
            throw EmailOtpStartError.missingChallengeIdentifier
        }

        return OtpChallenge(deviceID: deviceID, preAuthSessionID: preAuthSessionID, email: email)
    }

    private static func stringValue(_ value: Any?) -> String? {
        guard let string = value as? String, !string.isEmpty else {
            return nil
        }
        return string
    }
}
