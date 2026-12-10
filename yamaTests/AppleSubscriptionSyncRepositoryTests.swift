import Foundation
import Testing
@testable import yama

@MainActor
struct AppleSubscriptionSyncRepositoryTests {
    @Test func syncPostsSignedTransactionWithAuthenticatedRequest() async throws {
        let transport = AppleSyncHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("{\"provider\":\"apple\",\"product_id\":\"pro\",\"is_pro\":true,\"expires_at\":\"2030-08-01T12:00:00Z\",\"last_verified_at\":\"2030-07-01T12:00:00Z\"}".utf8)
        ))
        let repository = makeRepository(transport: transport, accessToken: "access-token")

        let response = try await repository.sync(signedTransactionInfo: "apple-jws")

        #expect(response.entitlements == UserEntitlements(
            isPro: true,
            expiresAt: ISO8601DateFormatter().date(from: "2030-08-01T12:00:00Z"),
            productID: "pro"
        ))
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].method == .post)
        #expect(transport.requests[0].url.absoluteString == "https://example.com/v1/be/billing/apple/sync")
        #expect(transport.requests[0].headers["Authorization"] == "Bearer access-token")
        #expect(transport.requests[0].headers["Content-Type"] == "application/json")
        #expect(try JSONSerialization.jsonObject(with: transport.requests[0].body!) as? [String: String] == [
            "signed_transaction_info": "apple-jws"
        ])
    }

    @Test func syncRejectsUnsafeEntitlementResponse() async {
        let transport = AppleSyncHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("{\"provider\":\"apple\",\"product_id\":\"wrong\",\"is_pro\":true,\"expires_at\":\"2030-08-01T12:00:00Z\"}".utf8)
        ))
        let repository = makeRepository(transport: transport)

        await #expect(throws: AppleSubscriptionSyncError.invalidResponse) {
            try await repository.sync(signedTransactionInfo: "apple-jws")
        }
    }

    @Test(arguments: [
        (400, AppleSubscriptionSyncError.invalidTransaction),
        (401, .unauthorized),
        (403, .forbidden),
        (409, .accountMismatch),
        (503, .server(statusCode: 503))
    ])
    func syncClassifiesServerErrors(statusCode: Int, expected: AppleSubscriptionSyncError) async {
        let repository = makeRepository(transport: AppleSyncHTTPTransport(response: HTTPResponse(
            statusCode: statusCode,
            headers: [:],
            body: Data()
        )))

        await #expect(throws: expected) {
            try await repository.sync(signedTransactionInfo: "apple-jws")
        }
    }

    @Test func syncRejectsEmptyJWSWithoutRequest() async {
        let transport = AppleSyncHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let repository = makeRepository(transport: transport)

        await #expect(throws: AppleSubscriptionSyncError.invalidTransaction) {
            try await repository.sync(signedTransactionInfo: " \n ")
        }
        #expect(transport.requests.isEmpty)
    }

    private func makeRepository(
        transport: any HTTPTransporting,
        accessToken: String? = nil
    ) -> AppleSubscriptionSyncRepository {
        AppleSubscriptionSyncRepository(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(currentAccessTokenValue: accessToken),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            ),
            endpoints: ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                allowsRuntimeOverride: true
            ))
        )
    }
}

private final class AppleSyncHTTPTransport: HTTPTransporting {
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
