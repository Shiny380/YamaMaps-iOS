import Foundation

enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

enum HTTPCachePolicy: Equatable, Sendable {
    case useProtocolCachePolicy
    case reloadIgnoringLocalCacheData
    case reloadIgnoringLocalAndRemoteCacheData
    case returnCacheDataElseLoad
    case returnCacheDataDontLoad
    case reloadRevalidatingCacheData

    init(_ policy: URLRequest.CachePolicy) {
        switch policy {
        case .useProtocolCachePolicy: self = .useProtocolCachePolicy
        case .reloadIgnoringLocalCacheData: self = .reloadIgnoringLocalCacheData
        case .reloadIgnoringLocalAndRemoteCacheData: self = .reloadIgnoringLocalAndRemoteCacheData
        case .returnCacheDataElseLoad: self = .returnCacheDataElseLoad
        case .returnCacheDataDontLoad: self = .returnCacheDataDontLoad
        case .reloadRevalidatingCacheData: self = .reloadRevalidatingCacheData
        @unknown default: self = .useProtocolCachePolicy
        }
    }

    var urlRequestValue: URLRequest.CachePolicy {
        switch self {
        case .useProtocolCachePolicy: .useProtocolCachePolicy
        case .reloadIgnoringLocalCacheData: .reloadIgnoringLocalCacheData
        case .reloadIgnoringLocalAndRemoteCacheData: .reloadIgnoringLocalAndRemoteCacheData
        case .returnCacheDataElseLoad: .returnCacheDataElseLoad
        case .returnCacheDataDontLoad: .returnCacheDataDontLoad
        case .reloadRevalidatingCacheData: .reloadRevalidatingCacheData
        }
    }
}

struct HTTPRequest: Equatable, Sendable {
    let url: URL
    let method: HTTPMethod
    let cachePolicy: HTTPCachePolicy
    var headers: [String: String]
    var body: Data?

    init(
        url: URL,
        method: HTTPMethod = .get,
        cachePolicy: HTTPCachePolicy = .useProtocolCachePolicy,
        headers: [String: String] = [:],
        body: Data? = nil
    ) {
        self.url = url
        self.method = method
        self.cachePolicy = cachePolicy
        self.headers = headers
        self.body = body
    }
}

struct HTTPResponse: Equatable, Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data
    var finalURL: URL? = nil
}

private func sameHTTPOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
    guard let lhsScheme = lhs.scheme?.lowercased(),
          let rhsScheme = rhs.scheme?.lowercased(),
          ["http", "https"].contains(lhsScheme),
          lhsScheme == rhsScheme,
          let lhsHost = lhs.host?.lowercased(),
          let rhsHost = rhs.host?.lowercased(),
          lhsHost == rhsHost else { return false }
    let defaultPort = lhsScheme == "https" ? 443 : 80
    return (lhs.port ?? defaultPort) == (rhs.port ?? defaultPort)
}

// Never forward Authorization across origins during a redirect.
private final class OriginScopedRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        var redirected = request
        if let from = response.url, let to = request.url, sameHTTPOrigin(from, to) {
            completionHandler(redirected)
        } else {
            redirected.setValue(nil, forHTTPHeaderField: "Authorization")
            completionHandler(redirected)
        }
    }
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
        urlRequest.cachePolicy = request.cachePolicy.urlRequestValue
        urlRequest.httpMethod = request.method.rawValue
        urlRequest.httpBody = request.body
        request.headers.forEach { urlRequest.setValue($1, forHTTPHeaderField: $0) }

        let (data, response) = try await session.data(for: urlRequest, delegate: OriginScopedRedirectDelegate())
        guard let httpResponse = response as? HTTPURLResponse else {
            throw HTTPTransportError.invalidHTTPResponse
        }

        let responseHeaders = httpResponse.allHeaderFields.reduce(into: [String: String]()) { partialResult, item in
            guard let key = item.key as? String else { return }
            partialResult[key] = String(describing: item.value)
        }

        return HTTPResponse(statusCode: httpResponse.statusCode, headers: responseHeaders, body: data, finalURL: httpResponse.url)
    }
}

enum RefreshRetryDecision: Equatable {
    case retryWithAccessToken(String)
    case doNotRetry
}

actor SessionRefreshCoordinator {
    private let authRepository: any SupabaseAuthing
    private var inFlightRefreshTask: Task<SupabaseSessionRefreshResult, Never>?

    init(authRepository: any SupabaseAuthing) {
        self.authRepository = authRepository
    }

    func retryDecision(requestAuthorizationHeader: String?) async -> RefreshRetryDecision {
        if let latestAccessToken = await authRepository.currentAccessToken(),
           !latestAccessToken.isEmpty,
           requestAuthorizationHeader != "Bearer \(latestAccessToken)" {
            return .retryWithAccessToken(latestAccessToken)
        }

        if let inFlightRefreshTask {
            return await map(await inFlightRefreshTask.value)
        }

        let task = Task<SupabaseSessionRefreshResult, Never> {
            await authRepository.refreshCurrentSession()
        }
        inFlightRefreshTask = task
        let result = await task.value
        inFlightRefreshTask = nil
        return await map(result)
    }

    private func map(_ result: SupabaseSessionRefreshResult) async -> RefreshRetryDecision {
        switch result {
        case .success(let accessToken):
            await authRepository.emitAuthSignal(.sessionRecovered)
            return .retryWithAccessToken(accessToken)
        case .transientFailure:
            await authRepository.emitAuthSignal(.transientFailure)
            return .doNotRetry
        case .terminalFailure:
            await authRepository.emitAuthSignal(.reauthenticationRequired)
            return .doNotRetry
        }
    }
}

struct SharedAuthenticatedHTTPClient {
    private let transport: any HTTPTransporting
    private let connectionMonitor: ServerConnectionMonitor?
    private let refreshCoordinator: SessionRefreshCoordinator
    private let authRepository: any SupabaseAuthing
    private let serverBaseURL: () -> String?

    init(
        transport: any HTTPTransporting = URLSessionHTTPTransport(),
        authRepository: any SupabaseAuthing,
        connectionMonitor: ServerConnectionMonitor? = nil,
        serverBaseURL: @escaping () -> String? = { try? RuntimeServerEnvironment.shared.currentServerBaseURLString() }
    ) {
        self.transport = transport
        self.serverBaseURL = serverBaseURL
        self.authRepository = authRepository
        self.connectionMonitor = connectionMonitor
        self.refreshCoordinator = SessionRefreshCoordinator(authRepository: authRepository)
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        let isTrusted = isTrustedOrigin(request.url)
        var authenticatedRequest = isTrusted ? await decorate(request) : request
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

            guard isTrusted, isTrustedOrigin(authenticatedRequest.url),
                  response.finalURL.map({ isTrustedOrigin($0) }) ?? true,
                  isUnauthorized(response), !hasRetriedAfterRefresh else {
                return response
            }

            switch await refreshCoordinator.retryDecision(
                requestAuthorizationHeader: authenticatedRequest.headers["Authorization"]
            ) {
            case .retryWithAccessToken(let accessToken):
                guard isTrustedOrigin(authenticatedRequest.url) else { return response }
                authenticatedRequest.headers["Authorization"] = "Bearer \(accessToken)"
                hasRetriedAfterRefresh = true
            case .doNotRetry:
                return response
            }
        }
    }

    private func isTrustedOrigin(_ url: URL) -> Bool {
        guard let base = serverBaseURL(), let server = URL(string: base) else { return false }
        return sameHTTPOrigin(url, server)
    }

    private func decorate(_ request: HTTPRequest) async -> HTTPRequest {
        var request = request
        if let accessToken = await authRepository.currentAccessToken(), !accessToken.isEmpty,
           isTrustedOrigin(request.url) {
            request.headers["Authorization"] = "Bearer \(accessToken)"
        }
        return request
    }

    private func isUnauthorized(_ response: HTTPResponse) -> Bool {
        response.statusCode == 401
    }
}
