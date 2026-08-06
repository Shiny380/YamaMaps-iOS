import Foundation
@testable import yama

final class StubEntitlementsHTTPTransport: HTTPTransporting {
    var entitlements: EntitlementsResponse
    var onFetch: (() -> Void)?
    private(set) var fetchCallCount = 0

    init(
        entitlements: EntitlementsResponse = EntitlementsResponse(isPro: false, expiresAt: nil, productID: nil),
        onFetch: (() -> Void)? = nil
    ) {
        self.entitlements = entitlements
        self.onFetch = onFetch
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        fetchCallCount += 1
        onFetch?()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return HTTPResponse(
            statusCode: 200,
            headers: [:],
            body: try encoder.encode(entitlements)
        )
    }
}

@MainActor
func makeEntitlementsRepository(
    transport: any HTTPTransporting
) -> EntitlementsRepository {
    EntitlementsRepository(client: makeEntitlementsHTTPClient(transport: transport))
}

@MainActor
func makeEntitlementsHTTPClient(
    transport: any HTTPTransporting
) -> SharedAuthenticatedHTTPClient {
    SharedAuthenticatedHTTPClient(
        transport: transport,
        authRepository: StubSupabaseSessionAuthRepository(),
        connectionMonitor: nil
    )
}
