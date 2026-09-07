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

    init(
        transport: any HTTPTransporting = URLSessionHTTPTransport(),
        authRepository: any SupabaseAuthing,
        connectionMonitor: ServerConnectionMonitor? = nil
    ) {
        self.transport = transport
        self.authRepository = authRepository
        self.connectionMonitor = connectionMonitor
        self.refreshCoordinator = SessionRefreshCoordinator(authRepository: authRepository)
    }

    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        var authenticatedRequest = await decorate(request)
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

            guard isUnauthorized(response), !hasRetriedAfterRefresh else {
                return response
            }

            switch await refreshCoordinator.retryDecision(
                requestAuthorizationHeader: authenticatedRequest.headers["Authorization"]
            ) {
            case .retryWithAccessToken(let accessToken):
                authenticatedRequest.headers["Authorization"] = "Bearer \(accessToken)"
                hasRetriedAfterRefresh = true
            case .doNotRetry:
                return response
            }
        }
    }

    private func decorate(_ request: HTTPRequest) async -> HTTPRequest {
        var request = request
        if let accessToken = await authRepository.currentAccessToken(), !accessToken.isEmpty {
            request.headers["Authorization"] = "Bearer \(accessToken)"
        }
        return request
    }

    private func isUnauthorized(_ response: HTTPResponse) -> Bool {
        response.statusCode == 401
    }
}
