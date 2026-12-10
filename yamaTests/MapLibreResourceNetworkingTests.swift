import Foundation
import Testing
@testable import yama
#if canImport(MapLibre)
import MapLibre
#endif

@MainActor
struct MapLibreResourceNetworkingTests {
    @Test func requestHandlerBridgesAuthenticatedResponseBackToURLLoading() async throws {
        let transport = StubMapResourceHTTPTransport(
            response: HTTPResponse(
                statusCode: 200,
                headers: ["Content-Type": "application/json"],
                body: Data("ok".utf8)
            )
        )
        let handler = MapResourceURLRequestHandler(
            client: SharedAuthenticatedHTTPClient(
                transport: transport,
                authRepository: StubSupabaseSessionAuthRepository(currentAccessTokenValue: "map-access"),
                connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
            )
        )
        var request = URLRequest(url: URL(string: "https://example.com/v1/tiles/styles.json")!)
        request.cachePolicy = .returnCacheDataElseLoad

        let (data, response) = try await handler.load(request)

        #expect(String(decoding: data, as: UTF8.self) == "ok")
        #expect(response.statusCode == 200)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].cachePolicy == .returnCacheDataElseLoad)
        #expect(transport.requests[0].headers["Authorization"] == "Bearer map-access")
    }

    #if canImport(MapLibre)
    @Test func installRegistersAuthenticatedProtocolOnSharedMapLibreSession() {
        MapLibreResourceNetworking.install(
            handler: MapResourceURLRequestHandler(
                client: SharedAuthenticatedHTTPClient(
                    transport: StubMapResourceHTTPTransport(
                        response: HTTPResponse(statusCode: 200, headers: [:], body: Data())
                    ),
                    authRepository: StubSupabaseSessionAuthRepository(),
                    connectionMonitor: nil,
                serverBaseURL: { "https://example.com" }
                )
            )
        )

        let classes = MLNNetworkConfiguration.sharedManager.sessionConfiguration.protocolClasses ?? []

        #expect(classes.contains { $0 == MapLibreAuthenticatedResourceURLProtocol.self })
    }
    #endif
}

private final class StubMapResourceHTTPTransport: HTTPTransporting {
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
