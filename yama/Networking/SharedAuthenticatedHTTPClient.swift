import Foundation

enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
}

struct HTTPRequest: Equatable, Sendable {
    let url: URL
    let method: HTTPMethod
    var headers: [String: String]
    var body: Data?

    init(
        url: URL,
        method: HTTPMethod = .get,
        headers: [String: String] = [:],
        body: Data? = nil
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }
}

struct HTTPResponse: Equatable, Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data
}

protocol HTTPTransporting {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

enum HTTPTransportError: Error, Equatable {
    case invalidHTTPResponse
}

struct URLSessionHTTPTransport: HTTPTransporting {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        request.headers.forEach { urlRequest.setValue($1, forHTTPHeaderField: $0) }

        let (data, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPTransportError.invalidHTTPResponse
        }

        let responseHeaders = httpResponse.allHeaderFields.reduce(into: [String: String]()) { partialResult, item in
            guard let key = item.key as? String else { return }
            partialResult[key] = String(describing: item.value)
        }

        return HTTPResponse(statusCode: httpResponse.statusCode, headers: responseHeaders, body: data)
    }
}

enum SessionRefreshResult: Equatable, Sendable {
    case success(SessionTokens)
    case invalidRefreshToken
    case transientFailure
}

protocol SessionRefreshing {
    func refreshSession(using refreshToken: String) async -> SessionRefreshResult
}

struct SessionRefreshService: SessionRefreshing {
    private let transport: any HTTPTransporting
    private let endpointBuilder: ServerEndpointBuilder

    init(
        transport: any HTTPTransporting = URLSessionHTTPTransport(),
        endpointBuilder: ServerEndpointBuilder = ServerEndpointBuilder()
    ) {
        self.transport = transport
        self.endpointBuilder = endpointBuilder
    }

    func refreshSession(using refreshToken: String) async -> SessionRefreshResult {
        do {
            let request = HTTPRequest(
                url: try endpointBuilder.authSessionRefreshURL(),
                method: .post,
                headers: [
                    "st-auth-mode": "header",
                    "Authorization": "Bearer \(refreshToken)",
                    "Content-Type": "application/json; charset=utf-8"
                ],
                body: Data("{}".utf8)
            )
            let response = try await transport.send(request)

            guard (200..<300).contains(response.statusCode) else {
                if response.statusCode == 401 || response.statusCode == 403 {
                    return .invalidRefreshToken
                }
                return .transientFailure
            }

            guard let accessToken = header(named: "st-access-token", in: response.headers), !accessToken.isEmpty else {
                return .transientFailure
            }

            let rotatedRefreshToken = header(named: "st-refresh-token", in: response.headers) ?? refreshToken
            return .success(SessionTokens(accessToken: accessToken, refreshToken: rotatedRefreshToken))
        } catch {
            return .transientFailure
        }
    }

    private func header(named name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

enum RefreshRetryDecision: Equatable {
    case retryWithAccessToken(String)
    case doNotRetry
}

actor SessionRefreshCoordinator {
    private let tokenStore: SecureTokenStore
    private let refresher: any SessionRefreshing
    private let unauthorizedNotifier: UnauthorizedNotifier?
    private var inFlightRefreshTask: Task<SessionRefreshResult, Never>?

    init(
        tokenStore: SecureTokenStore,
        refresher: any SessionRefreshing,
        unauthorizedNotifier: UnauthorizedNotifier?
    ) {
        self.tokenStore = tokenStore
        self.refresher = refresher
        self.unauthorizedNotifier = unauthorizedNotifier
    }

    func retryDecision(requestAuthorizationHeader: String?) async throws -> RefreshRetryDecision {
        if let latestAccessToken = try tokenStore.accessToken(),
           !latestAccessToken.isEmpty,
           requestAuthorizationHeader != "Bearer \(latestAccessToken)" {
            return .retryWithAccessToken(latestAccessToken)
        }

        guard let refreshToken = try tokenStore.refreshToken(), !refreshToken.isEmpty else {
            try tokenStore.clear()
            await notifyUnauthorized()
            return .doNotRetry
        }

        if let inFlightRefreshTask {
            return try await map(await inFlightRefreshTask.value)
        }

        let task = Task<SessionRefreshResult, Never> {
            await refresher.refreshSession(using: refreshToken)
        }
        inFlightRefreshTask = task
        let result = await task.value
        inFlightRefreshTask = nil

        return try await map(result)
    }

    private func map(_ result: SessionRefreshResult) async throws -> RefreshRetryDecision {
        switch result {
        case .success(let tokens):
            try tokenStore.saveTokens(tokens)
            return .retryWithAccessToken(tokens.accessToken)
        case .invalidRefreshToken:
            try tokenStore.clear()
            await notifyUnauthorized()
            return .doNotRetry
        case .transientFailure:
            return .doNotRetry
        }
    }

    private func notifyUnauthorized() async {
        guard let unauthorizedNotifier else { return }
        await MainActor.run {
            unauthorizedNotifier.notifyUnauthorized()
        }
    }
}

struct SharedAuthenticatedHTTPClient {
    private let transport: any HTTPTransporting
    private let tokenStore: SecureTokenStore
    private let connectionMonitor: ServerConnectionMonitor?
    private let refreshCoordinator: SessionRefreshCoordinator

    init(
        transport: any HTTPTransporting = URLSessionHTTPTransport(),
        tokenStore: SecureTokenStore = SecureTokenStore(),
        unauthorizedNotifier: UnauthorizedNotifier? = nil,
        connectionMonitor: ServerConnectionMonitor? = nil,
        refresher: (any SessionRefreshing)? = nil
    ) {
        self.transport = transport
        self.tokenStore = tokenStore
        self.connectionMonitor = connectionMonitor
        self.refreshCoordinator = SessionRefreshCoordinator(
            tokenStore: tokenStore,
            refresher: refresher ?? SessionRefreshService(),
            unauthorizedNotifier: unauthorizedNotifier
        )
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var authenticatedRequest = try decorate(request)
        var hasRetriedAfterRefresh = false

        while true {
            let response: HTTPResponse
            do {
                response = try await transport.send(authenticatedRequest)
                connectionMonitor?.reportTrackedRequestSuccess(for: authenticatedRequest.url)
            } catch {
                connectionMonitor?.reportTrackedRequestFailure(for: authenticatedRequest.url, error: error)
                throw error
            }

            try updateTokens(from: response)

            guard isUnauthorized(response), !hasRetriedAfterRefresh else {
                return response
            }

            switch try await refreshCoordinator.retryDecision(
                requestAuthorizationHeader: authenticatedRequest.headers["Authorization"]
            ) {
            case .retryWithAccessToken(let accessToken):
                authenticatedRequest.headers["st-auth-mode"] = "header"
                authenticatedRequest.headers["Authorization"] = "Bearer \(accessToken)"
                hasRetriedAfterRefresh = true
            case .doNotRetry:
                return response
            }
        }
    }

    private func decorate(_ request: HTTPRequest) throws -> HTTPRequest {
        var request = request
        request.headers["st-auth-mode"] = "header"

        if let accessToken = try tokenStore.accessToken(), !accessToken.isEmpty {
            request.headers["Authorization"] = "Bearer \(accessToken)"
        }

        return request
    }

    private func updateTokens(from response: HTTPResponse) throws {
        guard let accessToken = header(named: "st-access-token", in: response.headers), !accessToken.isEmpty else {
            return
        }

        let refreshToken: String?
        if let rotatedRefreshToken = header(named: "st-refresh-token", in: response.headers) {
            refreshToken = rotatedRefreshToken
        } else {
            refreshToken = try tokenStore.refreshToken()
        }
        try tokenStore.saveTokens(SessionTokens(accessToken: accessToken, refreshToken: refreshToken))
    }

    private func isUnauthorized(_ response: HTTPResponse) -> Bool {
        response.statusCode == 401 || response.statusCode == 403
    }

    private func header(named name: String, in headers: [String: String]) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}
