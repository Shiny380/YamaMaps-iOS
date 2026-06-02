import Foundation
import Testing
@testable import yama

@MainActor
struct FeedbackAPITests {

    @Test func submitFeedbackPostsExpectedPayloadToExpectedEndpoint() async throws {
        let transport = StubFeedbackHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let api = FeedbackAPI(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            ),
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            )
        )

        try await api.submitFeedback(
            userID: "user-1",
            name: "Taylor",
            email: "taylor@example.com",
            feedback: "This is enough feedback text to be useful."
        )

        #expect(transport.requests.count == 1)
        let request = transport.requests[0]
        #expect(request.url.absoluteString == "https://example.com/v0/be/feedback/submit")
        #expect(request.method == .post)
        let object = try #require(try JSONSerialization.jsonObject(with: request.body ?? Data()) as? [String: Any])
        #expect(object["userId"] as? String == "user-1")
        #expect(object["name"] as? String == "Taylor")
        #expect(object["email"] as? String == "taylor@example.com")
        #expect(object["feedback"] as? String == "This is enough feedback text to be useful.")
    }

    @Test func submitFeedbackFailureIncludesNonBlankResponseBody() async {
        let transport = StubFeedbackHTTPTransport(response: HTTPResponse(
            statusCode: 500,
            headers: [:],
            body: Data("server exploded".utf8)
        ))
        let api = FeedbackAPI(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
                unauthorizedNotifier: UnauthorizedNotifier(),
                connectionMonitor: nil
            ),
            endpoints: ServerEndpointBuilder(
                environmentProvider: RuntimeServerEnvironment(
                    configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                    allowsRuntimeOverride: true
                )
            )
        )

        await #expect(throws: FeedbackAPIError.invalidResponse(statusCode: 500, message: "server exploded")) {
            try await api.submitFeedback(userID: "user-1", name: nil, email: nil, feedback: "This is enough feedback text to be useful.")
        }
    }
}

private final class StubFeedbackHTTPTransport: HTTPTransporting {
    let response: HTTPResponse
    private(set) var requests: [HTTPRequest] = []

    init(response: HTTPResponse) {
        self.response = response
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        return response
    }
}
