import Foundation
import Testing
@testable import yama

@MainActor
struct EntitlementsRepositoryTests {
    @Test func fetchCurrentUserEntitlementsUsesAuthenticatedAPIAndParsesProResponse() async throws {
        let transport = EntitlementsHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("{\"is_pro\":true,\"expires_at\":\"2026-08-01T12:00:00Z\",\"product_id\":\"pro\"}".utf8)
        ))
        let repository = makeRepository(transport: transport, accessToken: "access-token")

        let entitlements = try await repository.fetchCurrentUserEntitlements()

        #expect(entitlements == UserEntitlements(
            isPro: true,
            expiresAt: ISO8601DateFormatter().date(from: "2026-08-01T12:00:00Z"),
            productID: "pro"
        ))
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].method == .get)
        #expect(transport.requests[0].url.absoluteString == "https://example.com/v1/be/me/entitlements")
        #expect(transport.requests[0].headers["Authorization"] == "Bearer access-token")
    }

    @Test func fetchCurrentUserEntitlementsParsesFreeResponse() async throws {
        let transport = EntitlementsHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("{\"is_pro\":false,\"expires_at\":null,\"product_id\":null}".utf8)
        ))
        let repository = makeRepository(transport: transport)

        #expect(try await repository.fetchCurrentUserEntitlements() == .free)
    }

    @Test func fetchCurrentUserEntitlementsRejectsFailedResponse() async {
        let repository = makeRepository(transport: EntitlementsHTTPTransport(response: HTTPResponse(
            statusCode: 503,
            headers: [:],
            body: Data()
        )))

        await #expect(throws: EntitlementsRepositoryError.invalidResponse(statusCode: 503)) {
            try await repository.fetchCurrentUserEntitlements()
        }
    }

    private func makeRepository(
        transport: any HTTPTransporting,
        accessToken: String? = nil
    ) -> EntitlementsRepository {
        EntitlementsRepository(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(currentAccessTokenValue: accessToken),
                connectionMonitor: nil
            ),
            endpoints: ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                allowsRuntimeOverride: true
            ))
        )
    }
}

private final class EntitlementsHTTPTransport: HTTPTransporting {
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
