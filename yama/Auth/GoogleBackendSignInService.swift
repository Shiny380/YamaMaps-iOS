import Foundation

protocol GoogleBackendSigningIn {
    func signIn(idToken: String) async throws -> ThirdPartyVerifyResult
}

struct ThirdPartyVerifyResult: Equatable, Sendable {
    let user: User
    let tokens: SessionTokens
}

protocol AuthRequestPerforming {
    func post(url: URL, headers: [String: String], body: Data) async throws -> AuthHTTPResponse
}

struct AuthHTTPResponse: Equatable, Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data
}

enum GoogleBackendSignInError: Error, Equatable {
    case missingAccessToken
    case invalidResponse(statusCode: Int)
    case invalidResponseBody
}

struct GoogleBackendSignInService: GoogleBackendSigningIn {
    private let configuration: AuthServerConfiguration
    private let requestPerformer: any AuthRequestPerforming

    init(
        configuration: AuthServerConfiguration = AuthServerConfiguration(),
        requestPerformer: any AuthRequestPerforming = URLSessionAuthRequestPerformer()
    ) {
        self.configuration = configuration
        self.requestPerformer = requestPerformer
    }

    func signIn(idToken: String) async throws -> ThirdPartyVerifyResult {
        let url = try configuration.authSignInUpURL()
        let body = try JSONSerialization.data(withJSONObject: Self.googlePayload(idToken: idToken))
        let response = try await requestPerformer.post(
            url: url,
            headers: ["st-auth-mode": "header"],
            body: body
        )

        guard (200..<300).contains(response.statusCode) else {
            throw GoogleBackendSignInError.invalidResponse(statusCode: response.statusCode)
        }

        guard let accessToken = Self.header(named: "st-access-token", in: response.headers),
              !accessToken.isEmpty else {
            throw GoogleBackendSignInError.missingAccessToken
        }

        let user = try Self.parseUser(from: response.body)
        let refreshToken = Self.header(named: "st-refresh-token", in: response.headers)

        return ThirdPartyVerifyResult(
            user: user,
            tokens: SessionTokens(accessToken: accessToken, refreshToken: refreshToken)
        )
    }

    static func googlePayload(idToken: String) -> [String: Any] {
        [
            "thirdPartyId": "google",
            "oAuthTokens": [
                "id_token": idToken
            ]
        ]
    }

    static func parseUser(from body: Data, fallbackEmail: String? = nil) throws -> User {
        guard let object = try JSONSerialization.jsonObject(with: body) as? [String: Any] else {
            throw GoogleBackendSignInError.invalidResponseBody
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
        guard let string = value as? String else {
            return nil
        }
        return string.isEmpty ? nil : string
    }
}

struct URLSessionAuthRequestPerformer: AuthRequestPerforming {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func post(url: URL, headers: [String: String], body: Data) async throws -> AuthHTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }

        let (data, response) = try await session.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw GoogleBackendSignInError.invalidResponseBody
        }

        let responseHeaders = httpResponse.allHeaderFields.reduce(into: [String: String]()) { partialResult, item in
            guard let key = item.key as? String else { return }
            partialResult[key] = String(describing: item.value)
        }

        return AuthHTTPResponse(statusCode: httpResponse.statusCode, headers: responseHeaders, body: data)
    }
}
