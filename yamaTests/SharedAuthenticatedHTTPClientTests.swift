import Foundation
import Testing
@testable import yama

@MainActor
struct SharedAuthenticatedHTTPClientTests {

    @Test func sendInjectsBearerTokenAndPassesRequestThroughTransport() async throws {
        let expectedResponse = HTTPResponse(
            statusCode: 200,
            headers: ["Content-Type": "application/json"],
            body: Data("ok".utf8)
        )
        let transport = StubHTTPTransport(response: expectedResponse)
        let repository = StubSupabaseSessionAuthRepository(currentAccessTokenValue: "access-token")
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )
        let request = HTTPRequest(
            url: URL(string: "https://example.com/v1/available_regions")!,
            method: .get,
            headers: ["Accept": "application/json"]
        )

        let response = try await client.send(request)

        #expect(response == expectedResponse)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].headers["Accept"] == "application/json")
        #expect(transport.requests[0].headers["Authorization"] == "Bearer access-token")
        #expect(transport.requests[0].headers["st-auth-mode"] == nil)
    }

    @Test func sendOmitsAuthorizationWhenNoAccessTokenExists() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: StubSupabaseSessionAuthRepository(),
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))

        #expect(transport.requests[0].headers["Authorization"] == nil)
        #expect(transport.requests[0].headers["st-auth-mode"] == nil)
    }

    @Test func sendRetriesOnceAfterSuccessfulRefresh() async throws {
        let transport = SequencedHTTPTransport(responses: [
            HTTPResponse(statusCode: 401, headers: [:], body: Data()),
            HTTPResponse(statusCode: 200, headers: [:], body: Data("ok".utf8))
        ])
        let repository = StubSupabaseSessionAuthRepository(
            currentAccessTokenValue: "old-access",
            refreshResult: .success("new-access")
        )
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))
        let requests = await transport.recordedRequests()

        #expect(response.statusCode == 200)
        #expect(requests.count == 2)
        #expect(requests[0].headers["Authorization"] == "Bearer old-access")
        #expect(requests[1].headers["Authorization"] == "Bearer new-access")
        #expect(repository.refreshCalls == 1)
        #expect(repository.emittedSignals == [.sessionRecovered])
    }

    @Test func sendReusesLatestAccessTokenWithoutRefreshingWhenAnotherRequestAlreadyRotatedIt() async throws {
        let repository = StubSupabaseSessionAuthRepository(currentAccessTokenValue: "old-access")
        let transport = HookedSequencedHTTPTransport(responses: [
            HTTPResponse(statusCode: 401, headers: [:], body: Data()),
            HTTPResponse(statusCode: 200, headers: [:], body: Data())
        ]) { sendCount in
            if sendCount == 1 {
                await repository.setCurrentAccessToken("new-access")
            }
        }
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))
        let requests = await transport.recordedRequests()

        #expect(response.statusCode == 200)
        #expect(requests.count == 2)
        #expect(requests[1].headers["Authorization"] == "Bearer new-access")
        #expect(repository.refreshCalls == 0)
    }

    @Test func sendTerminalRefreshFailureKeepsLocalStateAndReturnsOriginalResponse() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 401, headers: [:], body: Data()))
        let repository = StubSupabaseSessionAuthRepository(
            currentAccessTokenValue: "old-access",
            refreshResult: .terminalFailure
        )
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))

        #expect(response.statusCode == 401)
        #expect(repository.clearLocalSessionCalls.isEmpty)
        #expect(repository.emittedSignals == [.reauthenticationRequired])
    }

    @Test func sendTransientRefreshFailureKeepsLocalStateAndReturnsOriginalResponse() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 401, headers: [:], body: Data()))
        let repository = StubSupabaseSessionAuthRepository(
            currentAccessTokenValue: "old-access",
            refreshResult: .transientFailure
        )
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))

        #expect(response.statusCode == 401)
        #expect(repository.clearLocalSessionCalls.isEmpty)
        #expect(repository.refreshCalls == 1)
        #expect(repository.emittedSignals == [.transientFailure])
    }

    @Test func sendForbiddenResponseDoesNotRefreshOrClearSession() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 403, headers: [:], body: Data()))
        let repository = StubSupabaseSessionAuthRepository(
            currentAccessTokenValue: "old-access",
            refreshResult: .success("new-access")
        )
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            connectionMonitor: nil,
            serverBaseURL: { "https://example.com" }
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))

        #expect(response.statusCode == 403)
        #expect(repository.refreshCalls == 0)
        #expect(repository.clearLocalSessionCalls.isEmpty)
    }

    @Test func trackedSuccessfulRequestClearsConnectionIssueState() async throws {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        monitor.reportConnectionFailure()
        let client = SharedAuthenticatedHTTPClient(
            transport: StubHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data())),
            authRepository: StubSupabaseSessionAuthRepository(),
            connectionMonitor: monitor,
            serverBaseURL: { "https://example.com" }
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func trackedTransportFailureSetsConnectionIssueState() async {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let client = SharedAuthenticatedHTTPClient(
            transport: ThrowingHTTPTransport(error: URLError(.notConnectedToInternet)),
            authRepository: StubSupabaseSessionAuthRepository(),
            connectionMonitor: monitor,
            serverBaseURL: { "https://example.com" }
        )

        await #expect(throws: URLError.self) {
            _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))
        }

        #expect(monitor.hasConnectionIssue)
    }

    @Test func trackedCancelledTransportFailureDoesNotSetConnectionIssueState() async {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let client = SharedAuthenticatedHTTPClient(
            transport: ThrowingHTTPTransport(error: URLError(.cancelled)),
            authRepository: StubSupabaseSessionAuthRepository(),
            connectionMonitor: monitor,
            serverBaseURL: { "https://example.com" }
        )

        await #expect(throws: URLError.self) {
            _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v1/available_regions")!))
        }

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func untrackedTransportFailureDoesNotSetConnectionIssueState() async {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let client = SharedAuthenticatedHTTPClient(
            transport: ThrowingHTTPTransport(error: URLError(.timedOut)),
            authRepository: StubSupabaseSessionAuthRepository(),
            connectionMonitor: monitor,
            serverBaseURL: { "https://example.com" }
        )

        await #expect(throws: URLError.self) {
            _ = try await client.send(HTTPRequest(url: URL(string: "https://other.example.com/v1/available_regions")!))
        }

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func externalTilesKeepURLAndDoNotReceiveSessionTokenOrTriggerRefresh() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 401, headers: [:], body: Data()))
        let repository = StubSupabaseSessionAuthRepository(currentAccessTokenValue: "yama-token")
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            serverBaseURL: { "https://api.yamamaps.com" }
        )
        let url = URL(string: "https://api.mapbox.com/tiles?access_token=mapbox-token")!
        let response = try await client.send(HTTPRequest(url: url))
        #expect(response.statusCode == 401)
        #expect(transport.requests.count == 1)
        #expect(transport.requests.first?.url == url)
        #expect(transport.requests.first?.headers["Authorization"] == nil)
        #expect(repository.refreshCalls == 0)
    }

    @Test func localServerUsesConfiguredSchemeHostAndPort() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let repository = StubSupabaseSessionAuthRepository(currentAccessTokenValue: "yama-token")
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            authRepository: repository,
            serverBaseURL: { "http://192.168.1.10:8080" }
        )
        _ = try await client.send(HTTPRequest(url: URL(string: "http://192.168.1.10:8080/v1/tiles")!))
        _ = try await client.send(HTTPRequest(url: URL(string: "http://192.168.1.10:8081/v1/tiles")!))
        #expect(transport.requests[0].headers["Authorization"] == "Bearer yama-token")
        #expect(transport.requests[1].headers["Authorization"] == nil)
    }

    @Test func refreshCoordinatorUsesSingleFlightForConcurrentRefreshes() async {
        let repository = StubSupabaseSessionAuthRepository(
            currentAccessTokenValue: "old-access",
            refreshDelayNanoseconds: 50_000_000,
            refreshResult: .success("new-access")
        )
        let coordinator = SessionRefreshCoordinator(authRepository: repository)

        async let first = coordinator.retryDecision(requestAuthorizationHeader: "Bearer old-access")
        async let second = coordinator.retryDecision(requestAuthorizationHeader: "Bearer old-access")
        let decisions = await [first, second]

        #expect(decisions == [.retryWithAccessToken("new-access"), .retryWithAccessToken("new-access")])
        #expect(repository.refreshCalls == 1)
    }
}

private final class StubHTTPTransport: HTTPTransporting {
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

private actor SequencedHTTPTransport: HTTPTransporting {
    private let responses: [HTTPResponse]
    private var requests: [HTTPRequest] = []
    private var index = 0

    init(responses: [HTTPResponse]) {
        self.responses = responses
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        let response = responses[min(index, responses.count - 1)]
        index += 1
        return response
    }

    func recordedRequests() -> [HTTPRequest] {
        requests
    }
}

private actor HookedSequencedHTTPTransport: HTTPTransporting {
    private let responses: [HTTPResponse]
    private let onSend: @Sendable (Int) async -> Void
    private var requests: [HTTPRequest] = []
    private var index = 0

    init(responses: [HTTPResponse], onSend: @escaping @Sendable (Int) async -> Void) {
        self.responses = responses
        self.onSend = onSend
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        index += 1
        await onSend(index)
        return responses[min(index - 1, responses.count - 1)]
    }

    func recordedRequests() -> [HTTPRequest] {
        requests
    }
}

private struct ThrowingHTTPTransport: HTTPTransporting {
    let error: Error

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        throw error
    }
}
