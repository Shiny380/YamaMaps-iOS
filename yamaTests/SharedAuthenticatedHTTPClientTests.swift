import Foundation
import Testing
@testable import yama

@MainActor
struct SharedAuthenticatedHTTPClientTests {

    @Test func sendInjectsAuthHeadersAndPassesRequestThroughTransport() async throws {
        let expectedResponse = HTTPResponse(
            statusCode: 200,
            headers: ["Content-Type": "application/json"],
            body: Data("ok".utf8)
        )
        let transport = StubHTTPTransport(response: expectedResponse)
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "access-token", refreshToken: "refresh-token"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil
        )
        let request = HTTPRequest(
            url: URL(string: "https://example.com/v0/available_regions")!,
            method: .get,
            headers: ["Accept": "application/json"]
        )

        let response = try await client.send(request)

        #expect(response == expectedResponse)
        #expect(transport.requests.count == 1)
        #expect(transport.requests[0].url == request.url)
        #expect(transport.requests[0].method == request.method)
        #expect(transport.requests[0].headers["Accept"] == "application/json")
        #expect(transport.requests[0].headers["st-auth-mode"] == "header")
        #expect(transport.requests[0].headers["Authorization"] == "Bearer access-token")
    }

    @Test func sendAddsAuthModeHeaderWithoutAuthorizationWhenNoAccessTokenExists() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data()))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(transport.requests[0].headers["st-auth-mode"] == "header")
        #expect(transport.requests[0].headers["Authorization"] == nil)
    }

    @Test func sendUpdatesTokensFromNormalResponseHeaders() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: [
                "st-access-token": "new-access-token",
                "st-refresh-token": "new-refresh-token"
            ],
            body: Data()
        ))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access-token", refreshToken: "old-refresh-token"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(try tokenStore.loadTokens() == SessionTokens(accessToken: "new-access-token", refreshToken: "new-refresh-token"))
    }

    @Test func sendPreservesExistingRefreshTokenWhenResponseOnlyRotatesAccessToken() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: ["st-access-token": "new-access-token"],
            body: Data()
        ))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access-token", refreshToken: "old-refresh-token"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(try tokenStore.loadTokens() == SessionTokens(accessToken: "new-access-token", refreshToken: "old-refresh-token"))
    }

    @Test func sendLeavesStoredTokensUnchangedWhenResponseHasNoAccessTokenHeader() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(
            statusCode: 200,
            headers: ["st-refresh-token": "ignored-refresh-token"],
            body: Data()
        ))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access-token", refreshToken: "old-refresh-token"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(try tokenStore.loadTokens() == SessionTokens(accessToken: "old-access-token", refreshToken: "old-refresh-token"))
    }

    @Test func sendRetriesOnceAfterSuccessfulRefresh() async throws {
        let transport = SequencedHTTPTransport(responses: [
            HTTPResponse(statusCode: 401, headers: [:], body: Data()),
            HTTPResponse(statusCode: 200, headers: [:], body: Data("ok".utf8))
        ])
        let refresher = StubSessionRefresher(result: .success(SessionTokens(accessToken: "new-access", refreshToken: "new-refresh")))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access", refreshToken: "old-refresh"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil,
            refresher: refresher
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))
        let requests = await transport.recordedRequests()

        #expect(response.statusCode == 200)
        #expect(requests.count == 2)
        #expect(requests[0].headers["Authorization"] == "Bearer old-access")
        #expect(requests[1].headers["Authorization"] == "Bearer new-access")
        #expect(await refresher.callCount == 1)
        #expect(try tokenStore.loadTokens() == SessionTokens(accessToken: "new-access", refreshToken: "new-refresh"))
    }

    @Test func sendReusesLatestAccessTokenWithoutRefreshingWhenAnotherRequestAlreadyRotatedIt() async throws {
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access", refreshToken: "old-refresh"))
        let transport = HookedSequencedHTTPTransport(responses: [
            HTTPResponse(statusCode: 401, headers: [:], body: Data()),
            HTTPResponse(statusCode: 200, headers: [:], body: Data())
        ]) { sendCount in
            if sendCount == 1 {
                try tokenStore.saveTokens(SessionTokens(accessToken: "new-access", refreshToken: "new-refresh"))
            }
        }
        let refresher = StubSessionRefresher(result: .success(SessionTokens(accessToken: "unused", refreshToken: "unused")))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil,
            refresher: refresher
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))
        let requests = await transport.recordedRequests()

        #expect(response.statusCode == 200)
        #expect(requests.count == 2)
        #expect(requests[1].headers["Authorization"] == "Bearer new-access")
        #expect(await refresher.callCount == 0)
    }

    @Test func sendWithoutRefreshTokenSignsOutAndNotifiesUnauthorized() async throws {
        let notifier = UnauthorizedNotifier()
        var unauthorizedCount = 0
        notifier.addListener { unauthorizedCount += 1 }

        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 401, headers: [:], body: Data()))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: notifier,
            connectionMonitor: nil,
            refresher: StubSessionRefresher(result: .transientFailure)
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(response.statusCode == 401)
        #expect(try tokenStore.loadTokens() == nil)
        #expect(unauthorizedCount == 1)
    }

    @Test func sendInvalidRefreshTokenSignsOutAndNotifiesUnauthorized() async throws {
        let notifier = UnauthorizedNotifier()
        var unauthorizedCount = 0
        notifier.addListener { unauthorizedCount += 1 }

        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 401, headers: [:], body: Data()))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access", refreshToken: "old-refresh"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: notifier,
            connectionMonitor: nil,
            refresher: StubSessionRefresher(result: .invalidRefreshToken)
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(response.statusCode == 401)
        #expect(try tokenStore.loadTokens() == nil)
        #expect(unauthorizedCount == 1)
    }

    @Test func sendTransientRefreshFailureKeepsSessionAndReturnsOriginalResponse() async throws {
        let transport = StubHTTPTransport(response: HTTPResponse(statusCode: 401, headers: [:], body: Data()))
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access", refreshToken: "old-refresh"))
        let client = SharedAuthenticatedHTTPClient(
            transport: transport,
            tokenStore: tokenStore,
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: nil,
            refresher: StubSessionRefresher(result: .transientFailure)
        )

        let response = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(response.statusCode == 401)
        #expect(try tokenStore.loadTokens() == SessionTokens(accessToken: "old-access", refreshToken: "old-refresh"))
    }

    @Test func trackedSuccessfulRequestClearsConnectionIssueState() async throws {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        monitor.reportConnectionFailure()
        let client = SharedAuthenticatedHTTPClient(
            transport: StubHTTPTransport(response: HTTPResponse(statusCode: 200, headers: [:], body: Data())),
            tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: monitor
        )

        _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func trackedTransportFailureSetsConnectionIssueState() async {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let client = SharedAuthenticatedHTTPClient(
            transport: ThrowingHTTPTransport(error: URLError(.notConnectedToInternet)),
            tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: monitor
        )

        await #expect(throws: URLError.self) {
            _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))
        }

        #expect(monitor.hasConnectionIssue)
    }

    @Test func trackedCancelledTransportFailureDoesNotSetConnectionIssueState() async {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let client = SharedAuthenticatedHTTPClient(
            transport: ThrowingHTTPTransport(error: URLError(.cancelled)),
            tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: monitor
        )

        await #expect(throws: URLError.self) {
            _ = try await client.send(HTTPRequest(url: URL(string: "https://example.com/v0/available_regions")!))
        }

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func untrackedTransportFailureDoesNotSetConnectionIssueState() async {
        let monitor = ServerConnectionMonitor(serverBaseURL: "https://example.com")
        let client = SharedAuthenticatedHTTPClient(
            transport: ThrowingHTTPTransport(error: URLError(.timedOut)),
            tokenStore: SecureTokenStore(keychain: SharedInMemoryKeychainStore()),
            unauthorizedNotifier: UnauthorizedNotifier(),
            connectionMonitor: monitor
        )

        await #expect(throws: URLError.self) {
            _ = try await client.send(HTTPRequest(url: URL(string: "https://other.example.com/v0/available_regions")!))
        }

        #expect(!monitor.hasConnectionIssue)
    }

    @Test func refreshCoordinatorUsesSingleFlightForConcurrentRefreshes() async throws {
        let keychain = SharedInMemoryKeychainStore()
        let tokenStore = SecureTokenStore(keychain: keychain)
        try tokenStore.saveTokens(SessionTokens(accessToken: "old-access", refreshToken: "old-refresh"))
        let refresher = StubSessionRefresher(
            result: .success(SessionTokens(accessToken: "new-access", refreshToken: "new-refresh")),
            delayNanoseconds: 50_000_000
        )
        let coordinator = SessionRefreshCoordinator(
            tokenStore: tokenStore,
            refresher: refresher,
            unauthorizedNotifier: nil
        )

        async let first = coordinator.retryDecision(requestAuthorizationHeader: "Bearer old-access")
        async let second = coordinator.retryDecision(requestAuthorizationHeader: "Bearer old-access")
        let decisions = try await [first, second]

        #expect(decisions == [.retryWithAccessToken("new-access"), .retryWithAccessToken("new-access")])
        #expect(await refresher.callCount == 1)
        #expect(try tokenStore.loadTokens() == SessionTokens(accessToken: "new-access", refreshToken: "new-refresh"))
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
    private let onSend: @Sendable (Int) throws -> Void
    private var requests: [HTTPRequest] = []
    private var index = 0

    init(responses: [HTTPResponse], onSend: @escaping @Sendable (Int) throws -> Void) {
        self.responses = responses
        self.onSend = onSend
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        requests.append(request)
        index += 1
        try onSend(index)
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

private actor StubSessionRefresher: SessionRefreshing {
    let result: SessionRefreshResult
    let delayNanoseconds: UInt64
    private(set) var callCount = 0

    init(result: SessionRefreshResult, delayNanoseconds: UInt64 = 0) {
        self.result = result
        self.delayNanoseconds = delayNanoseconds
    }

    func refreshSession(using refreshToken: String) async -> SessionRefreshResult {
        callCount += 1
        if delayNanoseconds > 0 {
            try? await Task.sleep(nanoseconds: delayNanoseconds)
        }
        return result
    }
}
