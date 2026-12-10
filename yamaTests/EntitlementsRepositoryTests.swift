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
        let repository = makeRepository(
            transport: transport,
            accessToken: "access-token",
            now: { Date(timeIntervalSince1970: 1_700_000_000) }
        )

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

    @Test func fetchCurrentUserEntitlementsTreatsProWithoutExpiryAsFree() async throws {
        let repository = makeRepository(transport: EntitlementsHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: Data("{\"is_pro\":true,\"expires_at\":null,\"product_id\":\"pro\"}".utf8)
        )))

        #expect(try await repository.fetchCurrentUserEntitlements() == .free)
    }

    @Test func fetchCurrentUserEntitlementsTreatsExpiredProAsFree() async throws {
        let repository = makeRepository(
            transport: EntitlementsHTTPTransport(response: HTTPResponse(
                statusCode: 200,
                headers: [:],
                body: Data("{\"is_pro\":true,\"expires_at\":\"2026-08-01T12:00:00Z\",\"product_id\":\"pro\"}".utf8)
            )),
            now: { Date(timeIntervalSince1970: 1_800_000_000) }
        )

        #expect(try await repository.fetchCurrentUserEntitlements() == .free)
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
        accessToken: String? = nil,
        now: @escaping () -> Date = Date.init
    ) -> EntitlementsRepository {
        EntitlementsRepository(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(currentAccessTokenValue: accessToken),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            ),
            endpoints: ServerEndpointBuilder(environmentProvider: RuntimeServerEnvironment(
                configProvider: StubServerBaseURLProvider(serverURL: "https://example.com"),
                allowsRuntimeOverride: true
            )),
            now: now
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
