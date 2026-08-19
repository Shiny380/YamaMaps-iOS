import Foundation
@testable import yama

final class StubEntitlementsHTTPTransport: HTTPTransporting {
    var entitlements: EntitlementsResponse
    var onFetch: (() -> Void)?
    var responseDelayNanoseconds: UInt64 = 0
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
        if responseDelayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: responseDelayNanoseconds)
        }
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
    transport: any HTTPTransporting,
    now: @escaping () -> Date = { Date(timeIntervalSince1970: 0) }
) -> EntitlementsRepository {
    EntitlementsRepository(
        client: makeEntitlementsHTTPClient(transport: transport),
        endpoints: ServerEndpointBuilder(),
        now: now
    )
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
